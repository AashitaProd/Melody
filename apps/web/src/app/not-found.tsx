import type { Metadata } from "next";
import { Music } from "lucide-react";
import { BottomNavFallback, MobileTopBar, SidebarFallback } from "@/components/AppNav";
import { EmptyState, LinkButton } from "@/components/ui";

export const metadata: Metadata = { title: "Page not found" };

/** Any address with no page. Same frame as app/layout.tsx, with no tab highlighted. */
export default function NotFound() {
  return (
    <div className="min-h-dvh bg-bg">
      <aside className="fixed inset-y-0 left-0 z-30 hidden w-64 border-r border-line bg-bg px-4 py-6 lg:block">
        <SidebarFallback />
      </aside>
      <MobileTopBar />
      <main className="lg:pl-64">
        <div className="mx-auto w-full max-w-6xl px-4 pt-6 pb-28 sm:px-6 lg:px-10 lg:pt-10 lg:pb-16">
          <EmptyState
            icon={<Music className="size-6" />}
            title="Page not found"
            body="The link may be old or mistyped."
            action={<LinkButton href="/app">Go to home</LinkButton>}
          />
        </div>
      </main>
      <BottomNavFallback />
    </div>
  );
}
