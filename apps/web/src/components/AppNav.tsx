"use client";

import { Suspense } from "react";
import Link from "next/link";
import { usePathname } from "next/navigation";
import { History, Home, Library, LogIn, Mic, PlusCircle, Settings, SlidersHorizontal, User } from "lucide-react";
import { useAccount } from "@/lib/data";
import { Logo } from "./brand";
import { ThemeToggle } from "./ThemeToggle";
import { cx } from "./ui";

const NAV = [
  { href: "/app", label: "Home", icon: Home },
  { href: "/app/search", label: "Sing", icon: Mic },
  { href: "/app/create", label: "Create", icon: PlusCircle },
  { href: "/app/tools", label: "Tools", icon: SlidersHorizontal },
  { href: "/app/library", label: "Library", icon: Library },
  { href: "/app/profile", label: "Profile", icon: User },
] as const;

/** The sidebar has room for more; on phones History sits in the top bar. */
const SIDE_NAV = [...NAV.slice(0, 5), { href: "/app/history", label: "History", icon: History }, NAV[5]] as const;

function isActive(path: string | null, href: string) {
  if (!path) return false;
  if (href === "/app") return path === "/app";
  if (href === "/app/search" && path.startsWith("/app/catalog")) return true;
  if (href === "/app/profile" && path.startsWith("/app/coach")) return true;
  if (href === "/app/library" && (path.startsWith("/app/songs") || path.startsWith("/app/takes") || path.startsWith("/app/shayari"))) return true;
  return path === href || path.startsWith(`${href}/`);
}

const sideLink = (active: boolean) =>
  cx(
    "group flex h-11 items-center gap-3 rounded-xl px-3 text-[15px] font-medium transition-colors duration-150",
    active ? "bg-fg/[0.06] text-fg" : "text-muted hover:bg-fg/[0.04] hover:text-fg",
  );

function SidebarInner({ path }: { path: string | null }) {
  // Plan and credits come from GET /api/me and are shown only while billing is on.
  const { user, plan, billing, billingEnabled } = useAccount();
  const settingsActive = isActive(path, "/app/settings");
  return (
    <div className="flex h-full flex-col">
      <div className="px-2.5 pt-1 pb-8">
        <Logo href="/" />
      </div>
      <nav className="flex flex-col gap-0.5" aria-label="Main">
        {SIDE_NAV.map(({ href, label, icon: Icon }) => {
          const active = isActive(path, href);
          return (
            <Link key={href} href={href} aria-current={active ? "page" : undefined} className={sideLink(active)}>
              <Icon className={cx("size-[18px] transition-colors duration-150", active ? "text-accent" : "text-faint group-hover:text-muted")} strokeWidth={1.75} />
              {label}
            </Link>
          );
        })}
      </nav>
      <div className="mt-auto space-y-4">
        {billingEnabled && billing && (
          <Link href="/app/settings" className="block border-t border-line px-2.5 pt-4 transition-colors duration-150 hover:text-fg">
            <p className="text-sm font-medium text-fg">
              {plan === "pro" || billing.unlimited ? "Melody Pro" : `${billing.songCredits} free song${billing.songCredits === 1 ? "" : "s"} left`}
            </p>
            <p className="mt-0.5 text-xs text-muted">{plan === "pro" || billing.unlimited ? "Unlimited songs" : `${billing.dailyFreeCredits} new each day`}</p>
          </Link>
        )}
        <div className="flex flex-col gap-0.5">
          {user?.isGuest && (
            <Link href="/signin" className={sideLink(false)}>
              <LogIn className="size-[18px] text-faint group-hover:text-muted" strokeWidth={1.75} />
              Sign in
            </Link>
          )}
          <div className="flex items-center gap-1">
            <Link href="/app/settings" aria-current={settingsActive ? "page" : undefined} className={cx(sideLink(settingsActive), "flex-1")}>
              <Settings className={cx("size-[18px]", settingsActive ? "text-accent" : "text-faint group-hover:text-muted")} strokeWidth={1.75} />
              Settings
            </Link>
            <ThemeToggle />
          </div>
        </div>
      </div>
    </div>
  );
}

function BottomInner({ path }: { path: string | null }) {
  if (path?.endsWith("/sing")) return null;
  return (
    <nav aria-label="Main" className="fixed inset-x-0 bottom-0 z-40 border-t border-line bg-bg pb-[env(safe-area-inset-bottom)] lg:hidden">
      <div className="mx-auto grid max-w-lg grid-cols-6">
        {NAV.map(({ href, label, icon: Icon }) => {
          const active = isActive(path, href);
          return (
            <Link
              key={href}
              href={href}
              aria-current={active ? "page" : undefined}
              className="flex flex-col items-center gap-1 py-2.5 text-[11px] font-medium"
            >
              <Icon className={cx("size-[22px] transition-colors duration-150", active ? "text-accent" : "text-faint")} strokeWidth={1.75} />
              <span className={active ? "text-fg" : "text-faint"}>{label}</span>
            </Link>
          );
        })}
      </div>
    </nav>
  );
}

export function Sidebar() {
  return <SidebarInner path={usePathname()} />;
}
export function SidebarFallback() {
  return <SidebarInner path={null} />;
}
export function BottomNav() {
  return <BottomInner path={usePathname()} />;
}
export function BottomNavFallback() {
  return <BottomInner path={null} />;
}
function TopBarInner({ path }: { path: string | null }) {
  // On short phones the sing studio needs the whole screen; its back button leads out.
  const singing = path?.endsWith("/sing");
  return (
    <header className={cx("sticky top-0 z-30 flex h-14 items-center justify-between border-b border-line bg-bg px-4 lg:hidden [&>a]:min-h-11", singing && "max-lg:[@media(max-height:719px)]:hidden")}>
      <Logo href="/app" />
      <div className="flex items-center gap-2">
        <Link
          href="/app/history"
          aria-label="History"
          className="-m-1 grid size-11 place-items-center rounded-md text-muted transition-colors duration-150 hover:bg-fg/[0.05] hover:text-fg"
        >
          <History className="size-[18px]" strokeWidth={1.75} />
        </Link>
        <ThemeToggle />
        <Link
          href="/app/settings"
          aria-label="Settings"
          className="-m-1 grid size-11 place-items-center rounded-md text-muted transition-colors duration-150 hover:bg-fg/[0.05] hover:text-fg"
        >
          <Settings className="size-[18px]" strokeWidth={1.75} />
        </Link>
      </div>
    </header>
  );
}
function TopBarWithPath() {
  return <TopBarInner path={usePathname()} />;
}
/** The path is only known at request time on song pages, so it has its own Suspense boundary. */
export function MobileTopBar() {
  return (
    <Suspense fallback={<TopBarInner path={null} />}>
      <TopBarWithPath />
    </Suspense>
  );
}
