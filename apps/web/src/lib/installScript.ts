/** The part of lib/install.ts the root layout needs: plain strings, safe in a Server Component. */

/** Fired on window when Chrome's install offer arrives or the app gets installed. */
export const INSTALL_EVENT = "sm-install";

/**
 * Runs in <head> before the app loads: Chrome can offer installing before React is ready, and the
 * offer is fired only once. Our own button shows it, so Chrome's mini bar is held back.
 */
export const installCaptureScript = `(function(){addEventListener("beforeinstallprompt",function(e){e.preventDefault();window.__smInstall=e;dispatchEvent(new Event("${INSTALL_EVENT}"))});addEventListener("appinstalled",function(){window.__smInstall=null;window.__smInstalled=true;dispatchEvent(new Event("${INSTALL_EVENT}"))})})()`;
