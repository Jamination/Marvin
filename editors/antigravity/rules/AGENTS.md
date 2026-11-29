# Marvin (`.marv` files)

These rules apply only when the workspace has `.marv` files.

- Ask the compiler before you grep: it knows which `add` a call means. All print JSON;
  `line` and `col` start at 1.
  - Definition: `marvin query def <file:line:col>`
  - References: `marvin query refs <file:line:col>`
  - Type and signature: `marvin query hover <file:line:col>`
  - Declarations of a file: `marvin query symbols <file.marv>`
- After editing a `.marv` file, a system message that starts with `marvin check` lists the
  errors and warnings that are new. Fix them before you go on. To ask yourself:
  `marvin check --json -W <entry file>`, where the entry file is the one with `fn main`
  (`src/main.marv`): a file checked alone does not see what the others declare.
- What a diagnostic code means: `marvin explain E0401`.
- Format before finishing: `marvin fmt <file.marv | dir/>`.
