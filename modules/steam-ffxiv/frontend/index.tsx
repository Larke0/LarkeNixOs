// Once Steam's Final Fantasy XIV is installed, sets its launch options to start the
// ffxiv script (scripts/ffxiv.sh) instead of the official launcher.
//
// Only if they're empty, and once each time Steam starts or the game is installed. To
// use the official launcher, set them to just %command%.
import { definePlugin } from 'millennium';

declare const SteamClient: any;

const FFXIV = 39210;
const LAUNCH_OPTIONS = 'ffxiv --play %command%';
const POLL_MS = 5000;

// On this computer, not on another one Steam could stream it from
const installed = (): boolean => {
	const app = (window as any).appStore?.GetAppOverviewByAppID?.(FFXIV);
	return app?.local_per_client_data?.installed === true;
};

let done = false;
let subscription: any;

function stopListening() {
	subscription?.unregister?.();
	subscription = undefined;
}

function check() {
	if (!installed()) {
		done = false;
		stopListening();
		return;
	}
	if (done || subscription) return;
	subscription = SteamClient.Apps.RegisterForAppDetails(FFXIV, (details: any) => {
		if (done || typeof details?.strLaunchOptions !== 'string') return;
		done = true;
		if (details.strLaunchOptions.trim() === '') {
			SteamClient.Apps.SetAppLaunchOptions(FFXIV, LAUNCH_OPTIONS);
		}
		setTimeout(stopListening, 0); // subscription isn't set yet if this runs right away
	});
}

export default definePlugin(() => {
	const timer = setInterval(() => {
		try {
			check();
		} catch (error) {
			console.error('[ffxiv]', error);
		}
	}, POLL_MS);
	return {
		icon: null,
		content: <div>Starts Final Fantasy XIV through XIVLauncher.</div>,
		onDismount: () => {
			clearInterval(timer);
			stopListening();
		},
	};
});
