---
title: "The Shape of Language: What AI Geometry Can and Cannot Decode"
author: "[Frank Jung](https://www.linkedin.com/in/frankjung/)"
date: 16 December 2026
tags: [ai, bioacoustics, linguistics, llm, machine-learning]
---

![Banner: Clusters and parallel vectors in embedding space](images/banner.jpg)

AI can already tell you which bird is calling. It cannot yet tell you what the
call means. Between those two statements sits a three-rung ladder:
**classification and annotation** (demonstrated), **structural pattern
discovery** (emerging), and **translation** (unproven – and, in some cases,
possibly unprovable).

An [interview with Aza Raskin][startalk], co-founder of the [Earth Species
Project][esp] (ESP), sparked my interest in the "shape" of language: mapping
whale clicks or birdsong as geometric spaces so AI might align two
communication systems without a dictionary. One condition governs all three
rungs: shared reality. Models align systems readily when both describe the same
world, which is why LLMs bridge human disciplines far better than animal
signals.

## What "The Shape of Language" Means

When Raskin talks about the shape of language, he means **relational geometry**
in high-dimensional vector space. Rather than storing dictionary definitions, a
model places words or calls as points in continuous space based on how they
co-occur in context.

Distances and directions carry the structure. Related concepts cluster into
semantic neighbourhoods, while consistent vector shifts capture relationships
such as country-to-capital ([Mikolov et al.][word2vec]), verb tense, or social
role.

![Relational geometry in embedding space](images/dimensions.jpg)

*Relational geometry in embedding space: parallel shift vectors and semantic
neighbourhoods.*

## A Three-Rung Ladder for Bioacoustics

Applying machine learning to animal communication starts by dropping
human-centric assumptions about text and grammar. Non-human signals span pulsed
calls, whistles, echolocation clicks, substrate vibrations, and movement such
as honeybee waggle dances.

![Spectrograms of killer whale call, whistle, and click](images/whales.jpg)

*Killer whale acoustic spectrograms: pulsed call, whistle, and echolocation
click. Source: [ResearchGate][orca-spectrogram].*

### Rung 1: Classification and Annotation (Demonstrated)

ESP's actual tools focus on automatically labelling field recordings, not
chatting with animals. Its first [NatureLM-audio][naturelm-audio] model
combined an audio analyser with a language model, correctly identifying species
it had never heard before about 20 per cent of the time across a 200-species
test ([ESP announcement][naturelm-blog]).

Following an April 2026 update, ESP previewed [NatureLM-audio 2.0][naturelm-2]
on 30 November. The new version also reads spectrograms as images to outline
individual calls, label call types, and break songs into parts. It remains an
early preview – limited to 30-second demo clips, not yet publicly released,
strongest on birds, and still beaten by specialist tools on narrow tasks.

Crucially, its output is labelled data, not conversation. Declining the XPRIZE
for two-way interspecies communication on [10 December][esp-xprize], ESP noted
that two-way exchange is not its end goal; its approach starts with listening.

### Rung 2: Structural Pattern Discovery (Emerging)

The second rung looks for repeating patterns inside animal calls without
assuming human-like meaning. In 2024, [Project CETI][ceti-whale] analysed
8,nearly 9,000 Eastern Caribbean sperm whale click sequences (called codas) and
described a mix-and-match "phonetic alphabet" built from 18 rhythms, five
speeds, subtle shifts in timing, and extra clicks.

Rich structure still does not prove meaning – and the label itself is
contested. Marine mammal researcher Luke Rendell of the University of St
Andrews told [CNN][cnn-ceti] the "phonetic alphabet" description was "nothing
of the sort". Mapping the building blocks does not tell us what a coda means
to another whale.

### Rung 3: Translation (Unproven)

Dictionary-free translation comes from human text, not animal calls. [Conneau
et al.][muse] matched word spaces across two languages without any side-by-side
translations. Soon after, [Søgaard, Ruder, and Vulić][sogaard-2018] showed
where that shortcut fails: when the languages have very different structures,
cover different topics, or are trained differently.

More recently, [vec2vec][vec2vec] translated one AI model's internal word map
into another's without shared examples, recovering closely matching layouts.
That works because both models read the same human world – and the earlier
limits point straight to where cross-species translation hits a wall.

## Where Shared Geometry Hits a Wall

[The Platonic Representation Hypothesis][platonic] argues for **statistical
alignment**: as AI models grow larger across text, sound, and images, their
internal maps increasingly judge distances the same way. Yet its authors flag a
vital limit: different sensors capture different information, which caps how
far those maps can align.

Biologist Jakob von Uexküll called an organism's sensory and perceptual world
its *Umwelt*. A whale navigating deep water by echolocation or a honeybee
orienting by polarised light inhabits a different *Umwelt* from ours – echoing
Ludwig Wittgenstein's remark in *Philosophical Investigations* that if a lion
could speak, we could not understand him.

Researchers [Yovel and Rechavi][yovel-rechavi] call this the "Doctor Dolittle
challenge", and point to three practical hurdles:

1. **Context ambiguity:** observers easily project human categories onto animal
   behaviour.
2. **Spurious correlations:** unsupervised models latch onto recording
   artefacts without controlled behavioural experiments.
3. **Narrow communicative scope:** most signals evolved around bounded
   imperatives – alarm, territory, foraging, courtship – not open-ended chat.

Proving objective understanding may sometimes be impossible. Their gold
standard is behavioural: generate a synthetic signal that triggers a measurable
response, just as a call from another member of its own species would.

That bar collides with ESP's caution that playbacks should be used sparingly
for specific scientific questions. Because humpback songs spread culturally
between groups, racing to "sing" before knowing what songs mean could disrupt a
culture millions of years old – a live tension as initiatives like the Coller
Dolittle Challenge push playback testing forward.

## How LLM Geometry Bridges Human Disciplines

Where shared geometry struggles across species, it thrives across human
disciplines because both sides describe the same world. Inside an LLM, deeper
layers look past individual words to capture the role an idea plays:

- **Cross-modal alignment:** Tools like NatureLM-audio map audio into a
  language model's space, though models like CLIP still keep images and text in
  separate zones – a **modality gap** ([Liang et al.][modality-gap]).
- **Analogical transfer:** Fields from software to biology share everyday
  patterns such as hierarchies, dependencies, and feedback loops. LLMs reuse
  those patterns across fields in practice, without proving two problems are
  formally the same.
- **Conceptual neighbourhoods:** Ideas playing similar roles often sit close
  together on the model's internal map, offering good hunches to test rather
  than guaranteed shared meaning.

| Capability                   | Current status            | Main limit                                  |
| ---------------------------- | ------------------------- | ------------------------------------------- |
| Classification & annotation  | Demonstrated              | Struggles on rare or unheard species        |
| Structural pattern discovery | Emerging                  | Sound structure does not reveal meaning     |
| Interspecies translation     | Unproven                  | Different *Umwelt* and no shared dictionary |
| Cross-modal alignment        | Demonstrated, with limits | Input types stay in separate zones          |
| Analogical transfer          | Observed in practice      | Surface similarities can mislead            |
| Conceptual neighbourhoods    | Observed, not guaranteed  | Closeness offers hunches, not proof         |

## Geometry as a Compass, Not a Dictionary

Whether we are studying whale calls or linking human fields, the same rule
applies. Mapping the shape of data gives us a powerful compass for sorting huge
recording archives, spotting hidden patterns, and connecting distant ideas.

Trouble starts when we treat that compass as a dictionary. An AI map shows us
where to look; only real-world experiments and careful playback tests can
confirm what a call means. We may never fit another species' sensory world
neatly inside our own, yet LLMs have transformed the research itself – letting
scientists search, label, and test animal recordings at a scale no human team
could match by ear.

[esp]: https://www.earthspecies.org/
[naturelm-audio]: https://arxiv.org/abs/2411.07186
[naturelm-blog]: https://earthspecies.org/2024/11/11/introducing-naturelm-audio-an-audio-language-foundation-model-for-bioacoustics/
[naturelm-2]: https://earthspecies.org/2026/11/30/introducing-naturelm-audio-2-0-retrained-for-large-scale-animal-communication-research/
[esp-xprize]: https://earthspecies.org/2026/12/10/our-statement-on-xprize/
[orca-spectrogram]: https://www.researchgate.net/figure/Spectrograms-of-three-characteristic-killer-whale-sounds-sampling-rate-441-kHz_fig2_334744413
[ceti-whale]: https://doi.org/10.1038/s41467-024-47221-8
[cnn-ceti]: https://www.cnn.com/2024/05/13/world/sperm-whale-phonetic-alphabet-whale-calls-scn/index.html
[word2vec]: https://arxiv.org/abs/1310.4546
[muse]: https://arxiv.org/abs/1710.04087
[sogaard-2018]: https://aclanthology.org/P18-1072/
[vec2vec]: https://arxiv.org/abs/2505.12540
[platonic]: https://arxiv.org/abs/2405.07987
[yovel-rechavi]: https://doi.org/10.1016/j.cub.2023.06.063
[modality-gap]: https://arxiv.org/abs/2203.02053
[startalk]: https://youtu.be/YJOQFOXkxnE
