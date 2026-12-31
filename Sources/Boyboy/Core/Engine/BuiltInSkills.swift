import Foundation

public enum BuiltInSkills {
    public static let all: [BoyboySkill] = [
        automationSkill,
        documentDeliverablesSkill,
        generativeUISkill,
        tailwindCSSSkill
    ]

    // MARK: - 1. Automation

    private static let automationSkill = BoyboySkill(
        name: "automation",
        description: "Interactive guide to design, configure, test, and troubleshoot Boyboy scheduled automations. Use when the user wants a recurring scheduled task (e.g. daily digest, hourly check, morning summary) or asks why an automation missed a run.",
        body: """
        # Boyboy Scheduled Automations

        Guide the user step-by-step to design a reliable recurring automation in Boyboy. Skip any step the user already specified.

        ## 1. Gather Requirements (One Step at a Time)
        1. **Cadence**: Ask whether the task should run **Every N Minutes / Hourly** or **Daily at a Specific Time**.
        2. **Schedule Details**: Confirm the exact interval (e.g., every 30 min, every 6 hours) or daily local time (e.g., 09:00).
        3. **Self-Contained Task Prompt**: Help refine the prompt so each run works cleanly without relying on prior chat context. Specify exact sources (linked project files, URLs, or web search queries) and the desired output format (bullet summary, table, checklist).
        4. **Model & Tools**:
           - Recommend an installed Ollama model suited to the task (fast 4B–8B model for summaries; stronger tool-calling model if reading files or searching the web).
           - Remind the user that unattended Boyboy automations only allow **read-only tools** (`list_directory`, `find_files`, `read_file`, `search_files`, `web_search`, `fetch_url`) for safety—destructive tools like `run_shell` are blocked in background runs.

        ## 2. Test Run First
        - Before leaving an automation running unattended, suggest running the prompt once right now (or clicking **Run Now** in Boyboy's **Automations** tab) to verify the model produces the expected output and has access to any linked project folder.

        ## 3. Setup Checklist for the User
        Give the user exact values to enter in **Boyboy → Automations → + New Automation**:
        - **Name**: Clear, descriptive title
        - **Model**: Chosen Ollama model
        - **Project**: Target project where each run's conversation will be saved
        - **Schedule**: Interval or Daily time
        - **Read-Only Tools**: Exact checkboxes to enable
        - **Prompt & System Prompt**: Copy-ready text

        ## 4. Troubleshooting Missed or Failed Runs
        1. Check that the automation's toggle is **Enabled** in the **Automations** tab.
        2. Check **Ollama** is running (`Ollama` green dot at bottom-left of Boyboy).
        3. Click **Open Chat** on the failed run in **Recent Runs** to inspect the exact error message.
        4. Verify **Settings → Desktop Notifications & Sounds** is enabled if the user expects completion alerts.
        """,
        scope: .builtIn,
        fileURL: URL(fileURLWithPath: "/builtin/skills/automation/SKILL.md")
    )

    // MARK: - 2. Document Deliverables

    private static let documentDeliverablesSkill = BoyboySkill(
        name: "document-deliverables",
        description: "Produces and verifies spreadsheets (.xlsx), Word documents (.docx), slide decks (.pptx), and PDFs (.pdf). Use when creating, editing, or filling .xlsx, .docx, .pptx, or .pdf files. Skip for plain Markdown, source code, or JSON/CSV files.",
        body: """
        # Document Deliverables (.xlsx, .docx, .pptx, .pdf)

        Follow these standards whenever producing or editing Office documents or PDFs on macOS:

        ## Core Principles
        1. **Preserve Existing Templates**: If the user provides a template file, inspect and edit it in place (preserving styles, headers, and structure) rather than rebuilding from scratch.
        2. **Use Live Formulas in Spreadsheets**: In `.xlsx` workbooks, always write real Excel formulas (`=SUM(B2:B10)`, `=AVERAGE(...)`, `=IF(...)`) instead of hardcoding calculated totals.
        3. **Editorial Structure & Consistency**:
           - Never dump raw scraped text or walls of unformatted paragraphs into a PDF or Word doc. Synthesize into clear `##` sections, concise 2–4 sentence paragraphs, bullet points, and Markdown tables (`| Metric | Value |`).
           - Format all numbers, dates, and currencies consistently across the entire document (e.g., always `£277,000` with commas, never mixing `277k`, `£277000`, and `GBP 277k`).
           - Set explicit column widths and headers in `.xlsx`; keep `.pptx` slides scannable (max 5–6 concise bullets per slide).

        ## Native Boyboy Document Tools (Zero External Dependencies)
        Always prefer Boyboy's built-in native macOS generators:
        - **PDF (`.pdf`)**: `create_pdf(path, title?, content)` — Markdown or HTML to multi-page vector PDF.
        - **Word (`.docx`)**: `create_docx(path, title?, content)` — Markdown to Microsoft Word / Apple Pages `.docx`.
        - **Excel (`.xlsx`)**: `create_xlsx(path, sheet_name?, csv_data)` — CSV table with styled header row, numeric types, and live Excel formulas (`=SUM(B2:B10)`).
        - **PowerPoint (`.pptx`)**: `create_pptx(path, title?, slides_markdown)` — Widescreen 16:9 presentation with slides separated by `---`.
        - **Existing Template Edits**: If the user asks to edit an existing `.xlsx`/`.docx`/`.pptx` template in place, check if Python (`openpyxl`/`python-docx`/`python-pptx`) is available via `run_shell`.

        ## Verification Before Finishing
        1. Confirm the output file exists at the requested path and has non-zero size (`list_directory`).
        2. For spreadsheets, verify formulas evaluate cleanly and no `#REF!`, `#DIV/0!`, or `#NAME?` errors were introduced.
        3. For PDFs or text-extractable docs, verify readability and summarize the exact file path and contents for the user.
        """,
        scope: .builtIn,
        fileURL: URL(fileURLWithPath: "/builtin/skills/document-deliverables/SKILL.md")
    )

    // MARK: - 3. Generative UI

    private static let generativeUISkill = BoyboySkill(
        name: "generative-ui",
        description: "How to build rich, self-contained interactive HTML widgets, diagrams, data visualizations, calculators, or mini web apps with Tailwind CSS and inline JavaScript. Use when visual or interactive output communicates better than plain text.",
        body: """
        # Generative UI (Interactive HTML Widgets & Visuals)

        Use this skill when the user asks for an interactive visualization, diagram, calculator, dashboard, educational walkthrough, or rich UI prototype.

        ## Workflow
        1. **Create a Self-Contained `.html` File**: Use `create_file` to save a single standalone `.html` file (with inline `<style>` / Tailwind and inline `<script>`) in the project folder or a user-specified directory.
        2. **Make It Immediately Usable**: Keep everything self-contained so opening the `.html` file directly in Safari/Chrome works with zero build step.
        3. **Offer Preview**: Give the user the exact file path and mention they can open it directly (`open <path>`) to interact with it.

        ## Design & Theming Standards
        - **Responsive & Clean**: Use fluid widths (`w-full`, `min-w-0`), clean spacing (`gap-*`), and responsive grids (`grid-cols-1 md:grid-cols-2`) so it looks great on any window size.
        - **Light & Dark Mode Friendly**: Support both light and dark color schemes cleanly (`prefers-color-scheme` or a built-in theme toggle) with high-contrast text and subtle borders.
        - **Typography & Sizing**: Minimum `12px` (`text-xs`) text size including SVG/chart labels; use `tabular-nums` for live numeric readouts and KPIs.
        - **Interactive Controls**: Keep controls focused and purposeful (sliders, toggles, tabs, live search/filter, animated SVG/Canvas charts) with instant reactive updates and zero broken dependencies.
        - **No Viewport Height Traps**: Avoid `h-screen` / `100vh` on inner containers that clip content; use comfortable padding and natural document flow.
        """,
        scope: .builtIn,
        fileURL: URL(fileURLWithPath: "/builtin/skills/generative-ui/SKILL.md")
    )

    // MARK: - 4. Tailwind CSS Development

    private static let tailwindCSSSkill = BoyboySkill(
        name: "tailwindcss-development",
        description: "Always use when the user mentions Tailwind or designs web pages, responsive grids, dashboards, navbars, cards, forms, or dark mode UI with Tailwind CSS v4. Skip for pure backend logic, database queries, or vanilla CSS.",
        body: """
        # Tailwind CSS v4 Development

        Follow Tailwind CSS v4 conventions whenever designing or editing HTML/JSX/Vue/Blade templates styled with Tailwind:

        ## Tailwind v4 Core Rules
        1. **CSS-First Configuration (`@theme`)**: Configure custom tokens in CSS using `@theme` instead of legacy `tailwind.config.js`:
           ```css
           @import "tailwindcss";

           @theme {
             --color-brand: oklch(0.72 0.11 178);
           }
           ```
        2. **Import Syntax**: Always use `@import "tailwindcss";` — never legacy `@tailwind base; @tailwind components; @tailwind utilities;`.
        3. **No Deprecated v3 Utilities**:
           - Use opacity modifiers (`bg-blue-500/50`, `text-white/75`, `border-zinc-700/40`) instead of `bg-opacity-*`, `text-opacity-*`, `border-opacity-*`.
           - Use `shrink-*` instead of `flex-shrink-*`, `grow-*` instead of `flex-grow-*`.
           - Use `text-ellipsis` instead of `overflow-ellipsis`.
           - Use `box-decoration-slice` / `box-decoration-clone` instead of `decoration-slice` / `decoration-clone`.

        ## Layout, Spacing & Dark Mode
        - **Use `gap-*` for Sibling Spacing**: Prefer `flex gap-6` or `grid gap-4` over per-child margins (`mr-*`, `mb-*`).
        - **Responsive First**: Build mobile-first layouts (`grid-cols-1 sm:grid-cols-2 lg:grid-cols-3`) and prevent flex/grid overflow with `min-w-0`.
        - **Dark Mode**: Whenever the project or component supports dark mode, pair light surfaces/text with `dark:` variants (e.g., `bg-white dark:bg-zinc-900 text-zinc-900 dark:text-zinc-100`).
        - **Clean Component Extraction**: Keep utility lists logically ordered (layout → spacing → sizing → typography → visual/color → states) and avoid redundant classes.
        """,
        scope: .builtIn,
        fileURL: URL(fileURLWithPath: "/builtin/skills/tailwindcss-development/SKILL.md")
    )
}
