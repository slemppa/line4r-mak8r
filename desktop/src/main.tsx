import { StrictMode } from "react";
import { createRoot } from "react-dom/client";
import { MotionConfig } from "motion/react";
import { api } from "./lib/api";
import { App } from "./App";
import "./styles.css";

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

createRoot(document.getElementById("root")!).render(
  <StrictMode>
    <MotionConfig reducedMotion="user">
      <App />
    </MotionConfig>
  </StrictMode>,
);
