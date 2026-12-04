/// Bottom-nav tab indices for `AppStore.setTab`. Use these instead of raw numbers.
///
/// Same order as the web app's nav: Home, Search, Create, Tools, Library,
/// Profile. Coach is not a tab; it opens as a page from Home and Profile.
/// Settings opens from Profile.
abstract final class AppTab {
  static const home = 0;
  static const search = 1;
  static const create = 2;
  static const tools = 3;
  static const library = 4;
  static const profile = 5;
}
