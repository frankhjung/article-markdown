---
title: "Google Antigravity Models: A Quick Reference"
author: "[Frank Jung](https://www.linkedin.com/in/frankjung/)"
date: 19 December 2026
tags: [ai, llm, gemini, claude, antigravity, google]
---

![Banner: description](images/banner.jpg)

A Google AI Pro licence provides access to a growing lineup of frontier models,
each with different strengths, context windows, and quota costs. Knowing which
model to use for a given task saves both time and usage limits.

To keep track, I maintain a reference page in my [private wiki][dokuwiki] that
Gemini updates whenever Google releases or retires a model. Below is the current
guide to Google Antigravity's available models, effort levels, and quota
management.

## Google Antigravity Models

With a paid Google AI Pro subscription, Google Antigravity provides access to
frontier reasoning and orchestration models across Google DeepMind and
Anthropic. You can switch models at any time and adjust thinking effort levels
(`Low`, `Medium`, `High`, or `Extra`) on supported standalone models to balance
response speed, quota usage, and reasoning depth.

### Available Models (Google AI Pro)

| Model                                           | Available Effort Levels                         | Recommended Use Cases                                                                                                                                                                                                              |
| ----------------------------------------------- | ----------------------------------------------- | ---------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| **Orchestrator (Neon)** _(Recommended Default)_ | Per-role _(Configured in settings or `/model`)_ | Primary day-to-day feature work, bug fixes, refactoring, and multi-file debugging. Pairs **Gemini Neon** for planning and progress review with **Gemini Hydrogen** (default executor) for fast implementation.                     |
| **Orchestrator (Carbon)**                       | Per-role _(Configured in settings or `/model`)_ | Heavy, long-horizon software engineering, complex system architecture, and security reviews. Pairs **Gemini Carbon** as the architectural planner with **Gemini Hydrogen** (or another configured executor) for rapid execution.   |
| **Gemini Neon**                                 | Low, Medium _(Default)_, High, Extra (`xhigh`)  | Frontier-level reasoning at high speed for complex architecture, long-horizon coding (up to 512K token context), and tasks needing maximum depth (`Extra`). Default standalone model on paid Google AI Pro plans.                  |
| **Gemini Carbon**                               | Low, Medium _(Default)_, High                   | Deepest Google frontier reasoning (1M token context) for complex software engineering, security vulnerability analysis, scientific problem-solving, and demanding single-model agentic workflows.                                  |
| **Gemini Helium**                               | Low, Medium, High _(Default)_, Extra (`xhigh`)  | Fast, high-efficiency model built for focused execution, high-frequency coding workflows, and parallel subagent tasks (up to 512K token context). Available on all plans and default on Free, Plus, and standard trial accounts.   |
| **Gemini Hydrogen**                             | Low, Medium, High _(Default)_, Extra (`xhigh`)  | Fast everyday coding, scaffolding boilerplate, writing unit tests, package upgrades, and documentation updates without a separate planning phase (1M token context). Available on all tiers and default **Orchestrator** executor. |
| **Claude Opus 5.5**                             | Low, Medium _(Default)_, High                   | Complex architectural planning, intricate code reviews, and challenging edge-case debugging using Anthropic's frontier thinking model (paid non-trial plans only; also selectable as an **Orchestrator** planner).                 |
| **Claude Sonnet 5.5**                           | Low, Medium _(Default)_, High                   | Balanced full-stack implementation, UI and frontend generation, and reliable multi-step coding workflows (paid non-trial plans only; also selectable as an **Orchestrator** executor).                                             |

#### Custom Orchestrator Pairings

On paid Google AI Pro plans, **Orchestrator** is configurable rather than locked
to a fixed pair:

- **Supported Planners:** **Gemini Neon** (default), **Gemini Carbon**, and
  **Claude Opus 5.5**.
- **Supported Executors:** **Gemini Hydrogen** (default), **Gemini Helium**,
  **Gemini Neon**, and **Claude Sonnet 5.5**.

#### Built-in Stack Models

Antigravity also uses **Nano Banana 2** automatically behind the scenes for its
generative image tool when producing UI mockups, web or application assets, and
system or architecture diagrams. This model is managed automatically and is not
selectable in the model picker.

### Retired Models

Following the **30 November 2026** model cleanup, several transitional and
legacy models have been removed from Google AI Pro:

| Model                            | Status on Google AI Pro                                                                 | Recommended Replacement                                                         |
| -------------------------------- | --------------------------------------------------------------------------------------- | ------------------------------------------------------------------------------- |
| **Orchestrator (Argon)**         | **Retired** (30 November 2026)                                                          | Migrate to **Orchestrator (Carbon)** or **Orchestrator (Neon)**.                |
| **Gemini Argon**                 | **Removed** from Google AI Pro on 30 November 2026 (retained on Gemini Enterprise only) | Migrate to **Gemini Carbon** or **Gemini Neon**.                                |
| **Gemini 3.8 Flash**             | **Removed** from Google AI Pro on 30 November 2026 (retained on Gemini Enterprise only) | Migrate to **Gemini Helium** or **Gemini Hydrogen** (`Low` or `Medium` effort). |
| **GPT-OSS 120B**                 | **Retired** (30 November 2026)                                                          | Migrate to **Gemini Helium**, **Gemini Hydrogen**, or **Claude Sonnet 5.5**.    |
| **Claude Opus 4.6 / Sonnet 4.6** | **Retired** (18 November 2026)                                                          | Migrate to **Claude Opus 5.5** or **Claude Sonnet 5.5**.                        |

### Getting the Best from Google AI Pro

Google AI Pro quotas refresh on a rolling five-hour window up to a weekly
ceiling. Consumption scales with actual agent work done—context length,
multi-step tool loops, background subagents, and higher effort settings—rather
than a flat prompt count.

#### Default to Orchestrator Mode

Use **Orchestrator** with **Gemini Neon** for most multi-step coding, debugging,
and refactoring, and step up to **Gemini Carbon** (or **Claude Opus 5.5**) as
the planner for heavy architectural or security-critical work. The planner
handles read-only exploration, implementation planning, and progress reviews
while delegating file edits, builds, and test runs to the executor (**Gemini
Hydrogen** by default, or **Gemini Helium**). If the executor encounters
repeated errors or an unsettled design choice, control returns automatically to
the planner to revise the plan. Customise default planner/executor models and
thinking levels under `Settings > Models > Orchestrator Settings`, or hover
**Orchestrator** in the App model picker to override the planner for a single
conversation.

#### Escalate Effort Only When Needed

Start routine standalone tasks on `Low` or `Medium` effort to get faster
responses and preserve both your five-hour and weekly limits—especially when
running **Gemini Carbon**, which consumes more thinking tokens per turn. Reserve
`High` and `Extra` (`xhigh`) for difficult architecture decisions, subtle
concurrency bugs, or deep reviews. You can switch models and effort levels
mid-conversation without losing workspace context.

#### Drop to Helium or Hydrogen for Lightweight Work

Switch to **Gemini Helium** or **Gemini Hydrogen** at `Low` or `Medium` effort
for quick explanations, small edits, boilerplate, parallel subagent tasks, and
documentation updates (replacing the retired **Gemini 3.8 Flash**) so heavier
planner capacity stays available for complex work.

#### Use Separate Quota Pools

Active models in a paid Google AI Pro subscription draw from two separate quota
pools:

- **Gemini pool** (**Gemini Carbon**, **Neon**, **Helium**, **Hydrogen**, and
  Gemini roles in **Orchestrator**) — shared rolling five-hour and weekly Gemini
  quota, weighted by model complexity and effort level.
- **Third-party pool** (**Claude Opus 5.5** and **Claude Sonnet 5.5**, including
  Claude roles in **Orchestrator**) — separate rolling five-hour and weekly
  quota pool on paid non-trial plans.

If you approach a limit in the Gemini pool, switch to **Claude Sonnet 5.5** or
**Claude Opus 5.5** in the third-party pool (or vice versa) to continue working
while the other window resets.

#### Keep Context Lean and Configure Optional Overages

Long conversations resend accumulated history on every turn and burn quota
faster. Start a fresh conversation for unrelated tasks, or run `/compact` to
summarise long threads. If you prefer uninterrupted work over temporary caps,
enable AI credit overages via `/config` (or set `"useG1Credits": true` in
`~/.gemini/antigravity-cli/settings.json`).

### Switching Models and Checking Quotas

#### Desktop App and IDE

Select your model and thinking effort level directly from the model picker
dropdown beneath the prompt box. If you change models while the agent is
running, the new selection takes effect on the next turn within the same
conversation.

#### Antigravity CLI (agy)

List all model identifiers available to your account:

```bash
agy models
```

Launch a session with a specific model or effort level (`low`, `medium`, `high`,
`xhigh`, or `max`):

```bash
agy --model "Orchestrator (Neon)"
agy --model "Orchestrator (Carbon)"
agy --model gemini-4-carbon --effort medium
agy --model gemini-4-neon --effort xhigh
agy --model gemini-helium --effort high
agy --model gemini-4-hydrogen --effort low
agy --model claude-sonnet-5-5 --effort medium
```

Note that `--effort` and `/effort` do not apply to **Orchestrator**, as its
planner and executor thinking levels are configured inside `/model` or
**Orchestrator Settings**.

Useful interactive slash commands inside `agy`:

- `/model` — open the interactive model picker; highlight **Orchestrator** and
  use arrow keys to pick a planner (and `Tab` in `v1.5.14+` to choose an
  executor and per-role effort levels).
- `/effort` (or `/effort low`, `/effort medium`, `/effort high`,
  `/effort xhigh`) — open the effort picker or change reasoning depth
  mid-session for standalone models.
- `/usage` (alias `/quota`) — open the interactive quota panel showing live
  five-hour and weekly limits across model groups.
- `/compact` — summarise and trim conversation history to reduce token and quota
  usage.

[dokuwiki]:
  https://frankhjung.blogspot.com/2026/02/why-i-still-maintain-private-wiki-in.html
