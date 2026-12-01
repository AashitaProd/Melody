import type { Metadata } from "next";
import { CoachScreen } from "@/components/screens/CoachScreen";

export const metadata: Metadata = { title: "Coach" };

export default function Page() {
  return <CoachScreen />;
}
