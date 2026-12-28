import { defineConfig } from "vite";
import react from "@vitejs/plugin-react";
import tailwindcss from "@tailwindcss/vite";

// assetsInlineLimit: palvelimen CSP sallii fontit vain omina tiedostoinaan.
// Tauri odottaa kiinteää porttia; selaimessa /api ohjataan paja-devserveriin.
export default defineConfig({
  plugins: [react(), tailwindcss()],
  clearScreen: false,
  server: {
    port: 1420,
    strictPort: true,
    proxy: { "/api": "http://127.0.0.1:1421" },
  },
  envPrefix: ["VITE_", "TAURI_"],
  build: { target: "es2022", sourcemap: false, assetsInlineLimit: 0, chunkSizeWarningLimit: 1500 },
});
