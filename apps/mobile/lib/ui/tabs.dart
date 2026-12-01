/// Bottom-nav tab indices for `AppStore.setTab`. Use these instead of raw numbers.
///
/// Phase 1 layout: Home, Search, Create, Library, Profile. Coach is no longer a
/// tab; it opens as a page from Home and Profile.
abstract final class AppTab {
  static const home = 0;
  static const search = 1;
  static const create = 2;
  static const library = 3;
  static const profile = 4;
}
