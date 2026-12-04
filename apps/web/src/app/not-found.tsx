import type { Metadata } from "next";
import { LinkButton } from "@/components/ui";
import { SiteHeader } from "@/components/landing/SiteHeader";
import { SiteFooter } from "@/components/landing/SiteFooter";
import { MusicScene } from "@/components/site/MusicScene";
import { SITE_NAV } from "@/lib/siteNav";

export const metadata: Metadata = { title: "Page not found" };

/** Any address with no page: the public site's frame, a small music animation and one way home. */
export default function NotFound() {
  return (
    <div className="flex min-h-dvh flex-col overflow-x-clip">
      <SiteHeader nav={SITE_NAV} />

      <main className="flex flex-1 flex-col items-center justify-center pb-20 text-center">
        <MusicScene height={200} disc="sm" className="max-w-2xl [mask-image:linear-gradient(90deg,transparent,#000_18%,#000_82%,transparent)]" />
        <h1 className="mt-4 px-4 text-3xl font-bold tracking-[-0.03em] sm:text-[2.5rem]">Page not found</h1>
        <LinkButton href="/" size="lg" className="mt-8 !rounded-full">
          Go to home
        </LinkButton>
      </main>

      <SiteFooter />
    </div>
  );
}
