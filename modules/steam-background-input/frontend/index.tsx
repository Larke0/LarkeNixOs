// Steam sends the controller to Big Picture also while you're in a game that
// wasn't started from it, or that Steam doesn't see. It then moves around in the
// background, with sounds. This drops those buttons while no Steam window has the
// focus. Steam's overlay in a game and its on-screen keyboard still get them.
//
// If anything here fails, Big Picture gets the controller as usual.
import { definePlugin, ffi } from 'millennium';

const BIG_PICTURE_APP = 769;
const SETTLE_MS = 300;
const FIND_MS = 1000;

const mainWindow = () => (window as any).SteamUIStore?.WindowStore?.GamepadUIMainWindowInstance;
const navigation = () => (window as any).FocusNavController;

let focused = true;
let asking = false;
let askAgain = false; // It may have changed since the question
let watched: Window | undefined;

async function refresh() {
	if (asking) {
		askAgain = true;
		return;
	}
	asking = true;
	try {
		focused = (await ffi<[], string>('SteamFocused')()) !== 'no';
	} catch {
		focused = true;
	} finally {
		asking = false;
	}
	if (askAgain) {
		askAgain = false;
		await refresh();
	}
}

// Again a bit later, in case Hyprland hadn't written it yet
function refreshSoon() {
	refresh();
	setTimeout(refresh, SETTLE_MS);
}

function unwatch() {
	watched?.removeEventListener?.('focus', refreshSoon);
	watched?.removeEventListener?.('blur', refreshSoon);
	watched = undefined;
}

function watch() {
	const current = mainWindow()?.BrowserWindow;
	if (current === watched) return;
	unwatch();
	watched = current;
	watched?.addEventListener('focus', refreshSoon);
	watched?.addEventListener('blur', refreshSoon);
	refreshSoon();
}

// Whether the button would go to Big Picture's own window
function isForBigPicture(): boolean {
	const main = mainWindow();
	if (!main?.BrowserWindow || main.VirtualKeyboardManager?.IsShowingVirtualKeyboard?.Value) return false;
	const nav = navigation();
	// The Steam button, for a game's overlay
	const app = nav.m_nSystemKeyAppIDHint;
	if (app && app !== BIG_PICTURE_APP) return false;
	const context = nav.GetActiveContext?.() ?? nav.m_LastActiveContext;
	return !context || context.RootWindow === main.BrowserWindow;
}

const dropped = new Set<number>();

// Returns whether to drop the button
function onButton(button: number, down: boolean): boolean {
	try {
		// A release goes where its press went
		if (!down) return dropped.delete(button);
		watch();
		refresh(); // For the next one, in case a change of focus was missed
		if (focused || !isForBigPicture()) {
			dropped.delete(button);
			return false;
		}
		dropped.add(button);
		return true;
	} catch (error) {
		console.error('[background-input]', error);
		return false;
	}
}

export default definePlugin(() => {
	let handle: any;
	// Steam may still be starting, and Big Picture can open and close
	const timer = setInterval(() => {
		handle ??= navigation()?.SetCatchAllGamepadInput?.(onButton);
		watch();
	}, FIND_MS);
	return {
		icon: null,
		content: <div>Big Picture ignores the controller while another window has the focus.</div>,
		onDismount: () => {
			clearInterval(timer);
			handle?.Unregister?.();
			unwatch();
		},
	};
});
