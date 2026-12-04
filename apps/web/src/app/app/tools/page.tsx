import type { Metadata } from "next";
import { ToolsScreen } from "@/components/screens/ToolsScreen";

export const metadata: Metadata = { title: "Tools" };

export default function Page() {
  return <ToolsScreen />;
}
