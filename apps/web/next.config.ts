import type { NextConfig } from "next";

const nextConfig: NextConfig = {
  transpilePackages: ["@songmate/shared", "api"],
  cacheComponents: true,
  partialPrefetching: true,
  turbopack: {
    rules: {
      "*.css": {
        loaders: ["@tailwindcss/turbopack"],
        as: "*.css",
      },
    },
  },
};

export default nextConfig;
