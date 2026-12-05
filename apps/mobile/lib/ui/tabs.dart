/// Bottom-nav tab indices for `AppStore.setTab`. Use these instead of raw numbers.
///
/// Same order as the web app's nav: Home, Sing, Create, Tools, Profile. Your
/// songs and what you sang are on Sing; each page keeps its own history.
/// Coach is not a tab; it opens as a page from Home and Profile. Settings
/// opens from Profile.
abstract final class AppTab {
  static const home = 0;

  /// Sing: search any song, your songs and what you sang.
  static const search = 1;
  static const create = 2;
  static const tools = 3;
  static const profile = 4;
}
