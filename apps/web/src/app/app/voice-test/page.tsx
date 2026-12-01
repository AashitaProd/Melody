import type { Metadata } from "next";
import { VoiceTestScreen } from "@/components/screens/VoiceTestScreen";

export const metadata: Metadata = { title: "Voice test" };

export default function Page() {
  return <VoiceTestScreen />;
}
