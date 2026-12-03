import type { Metadata } from "next";
import { SITE_WITHOUT_SEARCH } from "@/components/catalog/available";
import { SearchScreen } from "@/components/screens/SearchScreen";

export const metadata: Metadata = { title: SITE_WITHOUT_SEARCH ? "Sing a song" : "Search" };

export default function Page() {
  return <SearchScreen />;
}
