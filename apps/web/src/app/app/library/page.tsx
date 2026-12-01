import type { Metadata } from "next";
import { LibraryScreen } from "@/components/screens/LibraryScreen";

export const metadata: Metadata = { title: "Library" };

export default function Page() {
  return <LibraryScreen />;
}
