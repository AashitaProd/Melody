import type { Metadata } from "next";
import { ShayariListScreen } from "@/components/screens/ShayariListScreen";

export const metadata: Metadata = { title: "My shayari" };

export default function Page() {
  return <ShayariListScreen />;
}
