import { StrictMode } from "react";
import { createRoot } from "react-dom/client";
import { MotionConfig } from "motion/react";
import { isTauri } from "./lib/api";
import { App } from "./App";
import "./styles.css";

// Tauri-ikkunassa tausta on läpinäkyvä, jotta macOS:n vibrancy ja Windowsin Mica näkyvät.
if (isTauri && new URLSearchParams(location.search).get("chrome") !== "plain") {
  document.documentElement.classList.add("native-chrome");
}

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
