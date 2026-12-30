// Starting a game in Big Picture while another one is open asks to close that
// one first, and doesn't start the new one if you say no. Steam has this too,
// but only on SteamOS, and it doesn't know about games opened outside Steam.
// Those are the windows on Hyprland's games workspace.
//
// If anything here fails, the game starts as usual.
import { ConfirmModal, definePlugin, ffi, showModal } from 'millennium';

declare const SteamClient: any;

// Steam's app types that aren't games: software, tools and soundtracks
const NOT_GAMES = 2 | 4 | 8192;
const POLL_MS = 500;
const CLOSE_TIMEOUT_MS = 20000;

const sleep = (ms: number) => new Promise((resolve) => setTimeout(resolve, ms));
const store = () => (window as any).SteamUIStore;
const bigPicture = () => store()?.WindowStore?.GamepadUIMainWindowInstance?.BrowserWindow;

const openGames = async (): Promise<string[]> => {
	const titles = await ffi<[], string>('OpenGames')();
	return typeof titles === 'string' ? titles.split('\n').filter(Boolean) : [];
};

const closeGames = async (force: boolean) => {
	await ffi<[string], string>('CloseGames')(force ? 'force' : 'ask');
};

const isGame = (app: any) => !(app?.app_type & NOT_GAMES);
const idOf = (app: any): string => String(app.GetGameID?.() ?? app.gameid);

// The games Steam has open, except the one being started
const runningApps = (except: string): any[] =>
	(store()?.RunningApps ?? []).filter((app: any) => app && isGame(app) && idOf(app) !== except);

const nameOf = (gameId: string): string => {
	const app = (window as any).appStore?.GetAppOverviewByGameID?.(gameId);
	return app?.display_name ?? 'the new game';
};

let attempt = 0; // Goes up with each launch, so an older question gives up
let openDialog: any;
let startingOurselves: string | undefined;

function ask(title: string, description: string, ok: string): Promise<boolean> {
	openDialog?.Close?.();
	return new Promise((resolve) => {
		openDialog = showModal(
			<ConfirmModal
				strTitle={title}
				strDescription={description}
				strOKButtonText={ok}
				strCancelButtonText="Cancel"
				onOK={() => resolve(true)}
				onCancel={() => resolve(false)}
			/>,
			bigPicture(),
			{ strTitle: title, bNeverPopOut: true },
		);
	});
}

async function stillOpen(except: string): Promise<boolean> {
	return runningApps(except).length > 0 || (await openGames()).length > 0;
}

// Returns whether everything closed in time
async function closeAll(except: string, force: boolean): Promise<boolean> {
	for (const app of runningApps(except)) {
		SteamClient.Apps.TerminateApp(idOf(app), force);
	}
	await closeGames(force);
	const end = Date.now() + CLOSE_TIMEOUT_MS;
	while (Date.now() < end) {
		await sleep(POLL_MS);
		if (!(await stillOpen(except))) return true;
	}
	return false;
}

function start(gameId: string, source: number) {
	startingOurselves = gameId;
	SteamClient.Apps.RunGame(gameId, '', -1, source);
	setTimeout(() => {
		startingOurselves = undefined;
	}, 5000);
}

async function onLaunch(actionId: number, gameId: string, action: string, source: number) {
	if (action !== 'LaunchApp' || !bigPicture() || !ConfirmModal) return;
	if (startingOurselves === gameId) {
		startingOurselves = undefined;
		return;
	}
	const launched = (window as any).appStore?.GetAppOverviewByGameID?.(gameId);
	if (launched && !isGame(launched)) return;

	const mine = ++attempt;
	let names = runningApps(gameId).map((app) => app.display_name as string);
	// Right away if Steam already knows, so the game doesn't get to start
	if (names.length > 0) SteamClient.Apps.CancelGameAction(actionId);
	else {
		names = await openGames();
		if (names.length === 0 || mine !== attempt) return;
		SteamClient.Apps.CancelGameAction(actionId);
	}

	const open = [...new Set(names)].join(', ');
	const next = nameOf(gameId);
	try {
		let yes = await ask(
			`Close ${open}?`,
			`${open} is still open. Close it and start ${next}? Any unsaved progress will be lost.`,
			'Close and start',
		);
		if (!yes || mine !== attempt) return;
		if (!(await closeAll(gameId, false))) {
			if (mine !== attempt) return;
			yes = await ask(`${open} didn't close`, `Force it to close and start ${next}?`, 'Force close');
			if (!yes || mine !== attempt || !(await closeAll(gameId, true))) return;
		}
	} catch (error) {
		console.error('[one-game]', error);
	}
	if (mine === attempt) start(gameId, source);
}

export default definePlugin(() => {
	const handle = SteamClient.Apps.RegisterForGameActionStart((actionId: number, gameId: string, action: string, source: number) => {
		onLaunch(actionId, String(gameId), action, source).catch((error) => console.error('[one-game]', error));
	});
	return {
		icon: null,
		content: <div>Asks to close the open game before starting another one in Big Picture.</div>,
		onDismount: () => handle?.unregister?.(),
	};
});
