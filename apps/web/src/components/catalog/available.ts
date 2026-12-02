import { API_URL } from "@/lib/api";

/**
 * True when this build uses the site's own /api, which never has song search (see apps/api/src/serverless.ts).
 * Safe in server components. Other servers may have it off too: `useSearchOff` in ./session learns that.
 */
export const SITE_WITHOUT_SEARCH = API_URL === "";

/** The same build only has sample music, which can't sing in the user's voice. */
export const SITE_WITHOUT_OWN_VOICE = API_URL === "";
