import type { Metadata } from "next";
import { LooseNotesScreen } from "@/components/screens/NotesScreen";

export const metadata: Metadata = { title: "Note editor" };

export default function Page() {
  return <LooseNotesScreen />;
}
