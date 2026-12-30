# Browser testing

Keep the user's frontmost application and keyboard focus unchanged during tests. Use --smoke, --verify-library or --headless. For AppKit layout or focused-window geometry, launch the executable directly with --background --profile pointing at a disposable directory. It orders a mouse-inert test window below the user's windows under NSApplicationActivationPolicyProhibited. Use --commands to inspect the palette. Capture only the test window by its reported window number. Do not activate, click, send global keystrokes, or open the personal profile for automated tests. For comparison tools use recorded desktop data when safe background mode is unavailable.

Command overlays should be centered inside the browser's available page rectangle, excluding the sidebar, visible title bar and gutters. Check compact, wide, resized and narrow layouts against the actual WKWebView frame.
