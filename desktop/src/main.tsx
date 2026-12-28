import { StrictMode } from "react";
import { createRoot } from "react-dom/client";
import { MotionConfig } from "motion/react";
import { api, isTauri } from "./lib/api";
import { App } from "./App";
import "./styles.css";

// Dialogikirjasto lisää <style>-elementin; palvelimen CSP hyväksyy sen tällä arvolla.
if (!isTauri) {
  const nonce = document.querySelector<HTMLMetaElement>('meta[name="csp-nonce"]')?.content;
  Object.assign(window, { __webpack_nonce__: nonce });
}

// Kun ikkunalla on natiivi efekti (macOS vibrancy, Windows 11 Mica), tausta piirretään läpinäkyvänä.
api
  .info()
  .then((info) => info?.nativeChrome && document.documentElement.classList.add("native-chrome"))
  .catch(() => undefined);

// Estä selaimen oma kontekstivalikko muualla kuin teksteissä (natiivi tuntuma).
window.addEventListener("contextmenu", (e) => {
  const t = e.target as HTMLElement;
  if (!t.closest("input, textarea, .selectable, .prose-paja")) e.preventDefault();
});

// macOS:n WebKit ei tue app-region-määrettä, joten ikkunan raahaus ja zoomaus tehdään Taurin kautta.
if (isTauri && navigator.userAgent.includes("Mac")) {
  window.addEventListener("mousedown", (e) => {
    const t = e.target as HTMLElement;
    if (e.button !== 0 || !t.closest(".drag-region") || t.closest(".no-drag, button, a, input, textarea")) return;
    e.preventDefault();
    void import("@tauri-apps/api/window").then(({ getCurrentWindow }) =>
      e.detail === 2 ? getCurrentWindow().toggleMaximize() : e.detail === 1 ? getCurrentWindow().startDragging() : undefined,
    );
  });
}

createRoot(document.getElementById("root")!).render(
  <StrictMode>
    <MotionConfig reducedMotion="user">
      <App />
    </MotionConfig>
  </StrictMode>,
);
