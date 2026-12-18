import type { NextConfig } from "next";

const nextConfig: NextConfig = {
  experimental: {
    serverActions: {
      // La photo d'inscription peut peser 2 Mo : la limite par defaut (1 Mo) la refuserait.
      bodySizeLimit: "3mb",
    },
  },
};

export default nextConfig;
