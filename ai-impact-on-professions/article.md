---
title: "AI and the Professions: What History Suggests Comes Next"
author: "[Frank Jung](https://www.linkedin.com/in/frankjung/)"
date: 03 December 2026
tags: [ai, economics, history, mathematics, software-engineering, future-of-work]
---

![Banner: AI and the Professions](images/banner.jpg)

In November 2026, Anthropic mathematician Levent Alpöge released a
Claude-assisted proof of the Riemann Hypothesis as 17 million lines of
[Lean][riemann-lean]. The Lean and Mathlib communities certified it within a
day. Mathematicians say [understanding it could take years][tnw-riemann].

I have watched the same compression in my own field. In a couple of years, I
went from typing code line by line to directing, reviewing, and verifying
agents.

Software and mathematics fell first because both rest on rules that make outputs
cheap to check: code compiles, tests pass, proofs verify. Most professions have
no such compiler. History offers a [five-phase pattern][phases] for what happens
when AI reaches them – and it flags a risk I think we rarely discuss: the
disappearing apprenticeship.

## Four Precedents

Past automation waves rarely played out as pundits predicted. Four examples I
keep coming back to:

- **Bank tellers and ATMs:** [James Bessen's research][bessen-atm] shows teller
  numbers grew for years after ATMs arrived, because cheaper branches meant more
  branches. Tellers shifted towards sales and relationships. The decline came
  only later.
- **Spreadsheets:** [Planet Money][planet-money-spreadsheets] documented how
  they gutted routine bookkeeping while accounting grew into analysis and
  advice.
- **Radiology:** In 2016, [Geoffrey Hinton argued][hinton-radiology] that we
  should stop training radiologists because deep learning would outperform them
  within five years. Radiologists are still in demand, and a human is still
  accountable for every diagnosis.
- **Photography:** The camera did not kill painting. It pushed painters towards
  what the lens could not do.

## Five Overlapping Phases

Past disruptions follow five phases, and a profession rarely sits in just one.
Juniors doing routine work may already face [substitution][phase-2] while senior
practitioners are still in [dismissal][phase-1].

### Phase 1: Dismissal

Early output trails a competent practitioner, so the profession writes the
technology off as a toy. That criticism is usually right at the time, which is
why incumbents miss the slope of the curve. In software and mathematics, a
compiler or proof checker ended the argument quickly (I explain why Lean matters
in [an earlier post][why-lean]). Dismissal persists where quality is hard to
measure or the product is trust and presence: counselling, teaching, the trades.

### Phase 2: Substitution

The technology absorbs narrow tasks, not whole jobs. Aggregate employment looks
steady, so the profession dismisses the signal as noise. I think AI is deep in
this phase across software, customer service, translation, and junior legal and
analyst work, but the evidence is contested:

- An August 2026 update to Stanford's [canaries study][stanford-canaries], using
  ADP payroll data, found no evidence of economy-wide displacement. Yet
  employment of 22- to 25-year-olds in the most AI-exposed roles fell about 11
  per cent between November 2022 and June 2026, while rising about 10 per cent
  in the least exposed. The authors caution that these are descriptive facts,
  not causal estimates.
- A [New York Fed study][nyfed-jobs] found little sign of a distinct AI-driven
  decline in job postings, and no clear divergence between junior and senior
  roles.
- A [Ramp and Revelio Labs study][ramp-revelio] found entry-level headcount rose
  12 per cent at the heaviest AI adopters. The authors caution that those firms
  were already growing faster, and that the window is too short to rule out
  reallocation.

One framing fits much of this evidence: AI disrupts tasks from the bottom up,
not jobs from the top down, as [Fortune quotes Richardson][fortune-richardson]
putting it.

### Phase 3: Resistance

Professions defend their turf through credentialing, regulation, liability
rules, litigation, and bargaining. Some of it is self-interest; some is sound
risk management. It rarely stops adoption, but it shapes how adoption happens
and buys time. Judges have [sanctioned lawyers for fabricated
citations][mata-avianca], regulators require clearance and evidence for medical
AI while liability still sits with clinicians, and authors and guilds are
fighting over training rights. Software had almost no licensing gate, which I
suspect is part of why it moved so fast.

### Phase 4: Reorganisation

Gains arrive when work is rebuilt around the technology. [Paul David
showed][paul-david] that factories waited decades to profit from electric motors
because owners used them as drop-in replacements for central steam engines and
kept the old belts and shafts. Most professions are still bolting a chatbot onto
the old process.

Software is furthest along. In my own work, the hard part is no longer typing
code, but giving an agent precise instructions and verifying what it produces.

Mathematics shows both the promise and the limit. The Lean communities certified
the proof against four checks: the statement is correct, the library compiles,
the code proves exactly that statement, and independent checkers accept it. That
is verifiability at work. But certified is not understood, and Stanford's Brian
Conrad [criticised releasing a proof][tnw-riemann] its author does not fully
grasp.

Here the clock-speed mismatch bites. AI capability compounds in months, while
organisations, regulators, and training pipelines move in years.

### Phase 5: Redefinition

Roles fracture and re-form around whatever stays scarce: accountability, taste,
judgement, client trust. No profession has finished this. Software shows the
early outline, with a premium on engineers who own outcomes end to end.

## Where I Think Professions Sit Today

This is my own assessment, and it is contested.

| Profession             | Phase now                                              | Main constraint on the next                    |
| ---------------------- | ------------------------------------------------------ | ---------------------------------------------- |
| Software engineering   | [Substitution][phase-2] into [Reorganisation][phase-4] | Training the next generation of seniors        |
| Mathematics            | [Substitution][phase-2] into [Reorganisation][phase-4] | Formalisation tooling and proof norms          |
| Customer service       | [Substitution][phase-2]                                | Cost pressure outrunning [resistance][phase-3] |
| Law                    | [Substitution][phase-2] and [Resistance][phase-3]      | Liability and unauthorised-practice rules      |
| Accounting and audit   | [Substitution][phase-2] and [Resistance][phase-3]      | Certification and sign-off requirements        |
| Medicine and radiology | [Dismissal][phase-1] to [Resistance][phase-3]          | Regulation and clinical accountability         |
| Writing and journalism | [Substitution][phase-2] and [Resistance][phase-3]      | Provenance, copyright, and trust               |
| Trades and care work   | [Dismissal][phase-1]                                   | Embodiment and tacit skill                     |

## What Shapes the Pace

I see four traits shaping how quickly a profession moves through
[the phases][phases]:

1. **Can it be checked automatically?** Easy verification speeds up
   [substitution][phase-2].
2. **Who carries the blame?** Where a human must sign off or face liability,
   [resistance][phase-3] lasts longer.
3. **Does lower cost grow the pie?** Cheaper software or scans can mean more
   demand, not fewer jobs. Cheaper conveyancing does not make people buy more
   houses.
4. **Does it need hands or trust?** Physical craft and human care stay out of
   reach longest.

## The Apprenticeship Bottleneck

Earlier waves of automation mostly carved out specific tasks and left the career
ladder intact. Generative AI may not. The early evidence is mixed, but it is
aimed at the very entry-level drafting, triage, summarising, and compliance
checks through which juniors once learned their craft.

Entry-level jobs are the training pipeline, as [MIT Technology Review
argues][mit-tr]. If we trade away junior roles for efficiency today, we block
our own path to [redefinition][phase-5] tomorrow. When AI writes the first draft
and does the first review, who builds the judgement to become the senior expert
in 2040?

I suspect the professions that adapt best will redesign how newcomers learn
alongside the machine. Having mentored and guided IT graduates, I watch the
squeeze from both sides: most roles now ask for seniors, while outsourcing is
already pushing juniors out.

Which organisations will still employ them, and what can juniors learn from us
seniors that AI will not replace?

[riemann-lean]: https://leanprover-community.github.io/blog/posts/riemann-hypothesis/
[tnw-riemann]: https://thenextweb.com/news/anthropic-alpoge-claude-riemann-hypothesis-proof-lean
[bessen-atm]: https://www.imf.org/external/pubs/ft/fandd/2015/03/pdf/bessen.pdf
[planet-money-spreadsheets]: https://www.npr.org/sections/money/2015/02/25/389027988/episode-606-spreadsheets
[hinton-radiology]: https://www.youtube.com/watch?v=2HMPRXstSvQ
[why-lean]: https://frankhjung.blogspot.com/2026/08/why-lean.html
[stanford-canaries]: https://digitaleconomy.stanford.edu/app/uploads/2026/08/Canaries_August2026.pdf
[nyfed-jobs]: https://libertystreeteconomics.newyorkfed.org/2026/05/do-job-postings-show-early-labor-market-effects-of-ai/
[ramp-revelio]: https://ramp.com/data/ai-jobs-impact
[fortune-richardson]: https://fortune.com/2026/06/27/what-is-ai-impact-entry-level-jobs-stanford-adp-canaries-brynjolfsson-richardson/
[mata-avianca]: https://en.wikipedia.org/wiki/Mata_v._Avianca,_Inc.
[paul-david]: https://www.jstor.org/stable/2006600
[mit-tr]: https://www.technologyreview.com/2026/05/26/1137865/its-time-to-address-the-looming-crisis-in-entry-level-work/908/
[phase-1]: #phase-1-dismissal
[phase-2]: #phase-2-substitution
[phase-3]: #phase-3-resistance
[phase-4]: #phase-4-reorganisation
[phase-5]: #phase-5-redefinition
[phases]: #five-overlapping-phases
