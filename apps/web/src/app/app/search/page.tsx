import type { Metadata } from "next";
import { SearchScreen } from "@/components/screens/SearchScreen";

export const metadata: Metadata = { title: "Sing a song" };

export default function Page() {
  return <SearchScreen />;
}
