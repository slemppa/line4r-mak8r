// Windowsin release-buildissa ei avata konsoli-ikkunaa.
#![cfg_attr(not(debug_assertions), windows_subsystem = "windows")]

fn main() {
    paja_desktop_lib::run()
}
