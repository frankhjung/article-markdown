# Note 02: The Geometry of Meaning

Claude's review of [Note 01: The Shape of Language and LLM Representations](files/note-01.md).

**Verdict:** a fair, well-hedged lay summary, but the strongest claims rest on
hypotheses and weak sources, and it blurs what ESP has demonstrated with what
Raskin hopes for.

**Blog:**
If this is heading to a blog post, a useful framing is a three-rung ladder:
classification (demonstrated), structural pattern discovery (emerging), and
translation (unproven and perhaps unprovable). Your caveats then become the
spine of the piece rather than a closing section.

## What holds up

The core idea is sound. Models can capture relational structure (what sits near what, in which direction), and similar structure in two systems can sometimes be aligned without paired examples. The caveats section is the best part of the draft, especially the point that geometric similarity generates hypotheses rather than proving shared meaning.

## What I'd tighten

1. **ESP's actual work is mostly not "LLM geometry aligns languages".** NatureLM-audio connects a self-supervised pretrained audio encoder to LLaMA 3.1-8B, and its headline results are classification-style tasks. For example, it names the correct species about 20% of the time from a choice of two hundred unseen species. That is detection and labelling, not translation. ESP's own staff have said the goal is not a translator that lets us speak to other species. The draft's wording slides between the two.

2. **The "alignment without a dictionary" evidence comes from elsewhere.** The best recent support is vec2vec, which translates embeddings between models without any paired data and was published at NeurIPS 2025. It works between text models describing the same human world, though. Its authors frame it as a test of a stronger version of the Platonic Representation Hypothesis. The reported similarity figures differ between arXiv versions (0.92 in one, 0.96 in another), so cite a specific version.

3. **"Structural isomorphism" is too strong.** The Platonic Representation Hypothesis is a position paper. It argues that representations are converging, measured by how similarly models judge distances between datapoints. That is statistical alignment, not isomorphism. The authors also concede that different sensors may capture different information, limiting convergence. That concession is exactly the animal problem, and it deserves more than a clause.

4. **The missing critique.** Yovel and Rechavi (Current Biology, 2023) name three obstacles: determining context, validating unsupervised findings with controlled response experiments (AI latches onto spurious correlations), and the narrow set of contexts animals communicate about. They also propose that a real test means producing a measurable response in the animal as if from a conspecific. This is the standard your "ethological ground truth" line is gesturing at.

5. **Sourcing.** The `[cite: 1.1.3, 1.2.1]` tag is a leftover artefact and doesn't map to your numbered list. A Medium post is the only source for the transformer-internals claims, and the Guardian piece dates from 2022. Given your primary-source preference, swap in the papers named below. I couldn't verify the species list (belugas, elephants, crows) from what I retrieved, so check it against ESP's own pages.

6. **Currency.** NatureLM-audio has moved on: v1.1 arrived in April 2026, and ESP announced a version 2.0 retrained from scratch on 30 November 2026. The stray parenthetical defining "sensory world" (umwelt) also reads like pasted glossary text.

## Where the cross-disciplinary claim stands

Points 1 and 2 of your "bridging disciplines" section describe real behaviour: models do reuse analogies across fields. But "transfer" in practice is mostly anecdotal and benchmark-based, and "nearby regions" is an empirical observation, not a guarantee. The cross-modal point is the best supported, with one standing caveat: modality gaps. I'd label the first two as plausible and the third as demonstrated, with limits.

## Further areas of investigation

- **Unsupervised word translation.** Conneau et al.'s MUSE work and Søgaard et al.'s paper on its limits (from memory, so verify both). This is the proof of concept Raskin's argument leans on, and its failure modes (distant language pairs, mismatched domains) predict where animal alignment would struggle.
- **Measuring "similar geometry".** Kornblith et al. on CKA and representational similarity analysis in neuroscience. Conclusions can depend on the metric chosen.
- **Interpretability.** The linear representation hypothesis, probing and sparse autoencoders. These study what internal directions mean, which is the more direct answer to "how does internal representation aid understanding".
- **Sperm whale vocalisations.** Project CETI's combinatorial "phonetic alphabet" work (again from memory, so check it). It's the strongest structural analysis of a non-human system so far.
- **Playback validation.** The Coller Dolittle Challenge and how teams plan to test responses, which is where Yovel and Rechavi's criteria become practical.
- **Umwelt and Wittgenstein's lion.** Von Uexküll's concept and the philosophical question of whether shared geometry could ever imply shared meaning.
- **Benchmarks.** BEANS-Zero, to see what "state of the art" actually measures.
