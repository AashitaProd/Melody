import type { Metadata } from "next";
import { CreateScreen } from "@/components/screens/CreateScreen";

export const metadata: Metadata = { title: "Create a song" };

export default function Page() {
  return <CreateScreen />;
}
