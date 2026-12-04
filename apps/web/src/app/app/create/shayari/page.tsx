import type { Metadata } from "next";
import { ShayariCreateScreen } from "@/components/screens/ShayariCreateScreen";

export const metadata: Metadata = { title: "Create shayari" };

export default function Page() {
  return <ShayariCreateScreen />;
}
