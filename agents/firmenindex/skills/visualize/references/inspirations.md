# Inspirations

Visual references worth studying for the `visualize` skill — projects, pages, and tools
whose design or technique we want to borrow or one-up. Add to this list as you find them.

## [Archify](https://github.com/tt-a1i/archify)

**Agent skill for beautiful, verifiable architecture, workflow, sequence, data-flow, and
lifecycle diagrams — self-contained HTML with motion and crisp export.**
Homepage: <https://tt-a1i.github.io/archify/>

**Why it's here:** overlapping goals with `visualize` — self-contained HTML output, no
external runtime deps, and a strong visual bar. Worth studying for its approach to
diagram motion, crisp export, and how it keeps the output portable.

**Steal / compare:**
- Diagram motion + export quality vs. our inline SVG / Mermaid approach.
- How it structures self-contained HTML for complex diagrams.
- Where it's *better* than us (adopt) and where we're *better* (keep).

---

## [Diagram Design](https://github.com/cathrynlavery/diagram-design)

**29 editorial diagram types for Claude Code. Self-contained HTML + SVG. No shadows, no
Mermaid-slop.**

**Why it's here:** a direct design sibling to `visualize` — self-contained HTML + SVG with
an editorial (not AI-slop) aesthetic. Its "no shadows, no Mermaid-slop" stance lines up
with our own NO-AI-generated-accents principle.

**Steal / compare:**
- The 29 editorial diagram types — which overlap with our module catalog, which are new.
- Its SVG technique and editorial styling vs. our inline SVG / Mermaid.
- How it keeps pages clean and portable without runtime deps.

---

## [T3 Code](https://github.com/pingdotgg/t3code)

**Open-source control plane for coding agents (Theo's t3.gg). One fast desktop/web/phone
GUI driving Claude Code, Codex, Cursor, Pi, and any ACP agent. MIT.**
Homepage: <https://t3.codes/>

**Why it's here:** the benchmark for a *really good* agent GUI — it runs agents you're
already signed in to (no token reselling), syncs threads across desktop/web/mobile, and
treats performance as a feature ("a dropped frame is a bug"). Git worktrees, diffs, and
PRs are built into the thread flow.

**Steal / compare:**
- Overall UX bar: speed, frame budget, and how little friction there is between
  "agent ran" → "review diff" → "commit/push/PR".
- Thread + worktree model vs. our session/workspace model.
- Remote/phone flow — approving agent steps from a phone is a killer feature.

---

> More inspirations to be added later.
