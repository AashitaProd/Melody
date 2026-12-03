import type { Metadata } from "next";
import { IdeaHistoryScreen } from "@/components/screens/IdeaHistoryScreen";

export const metadata: Metadata = { title: "Your ideas" };

export default function Page() {
  return <IdeaHistoryScreen />;
}
