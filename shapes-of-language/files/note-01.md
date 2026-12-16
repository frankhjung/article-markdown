# Note 01: The Shape of Language and LLM Representations

## Question

I was listening to an interview with Aza Raskin who was talking about animal communication and the "shape" of languages. I'm interested to learn more about this. Specifically, how an LLMs internal representation aids in understanding across disciplines.

## Response

When Aza Raskin and the Earth Species Project talk about the "shape" of
language, they refer to the **relational geometry** formed by concepts inside a
high-dimensional vector space. Rather than treating words,
acoustic calls, or signals as isolated symbols with fixed dictionary entries,
machine learning models map co-occurrence and contextual relationships into
points and directions in a continuous space.

---

### The "Shape" of Language and Bioacoustics

In Raskin's framing, two distinct languages—or a human language and a
non-human communication system—do not need a bilingual dictionary if their
internal relational structures align. If concepts sit in analogous
neighbourhoods and share structural relationships (such as kinship,
alarm, foraging, or social hierarchy), the resulting constellations can be
aligned geometrically.

Applying this to animal communication shifts the focus from human-centric
categories to observable signal structure:

* **Acoustic and multimodal signals:** Animal communication spans pulsed calls,
  whistles, echolocation clicks, vibration, and movement (such as honeybee
  waggle dances) rather than discrete phonetic text.
* **Contextual and social structure:** Models trained on large-scale biological
  recordings—such as the Earth Species Project's work across species including
  whales, belugas, elephants, and crows—look for recurring patterns in timing,
  turn-taking, and social context rather than assuming a one-to-one mapping to
  human grammar.
* **Limits of structural overlap:** Where relational geometries overlap,
  translation or pattern matching becomes plausible; where a species' sensory
  world (Umwelt[^umwelt]) differs fundamentally from ours, the geometry may
  diverge or resist direct human equivalence.

![Relational geometry in embedding space. Source: Made with Google
AI](../images/dimensions.jpg)

---

### How LLM Internal Representations Bridge Disciplines

Inside a Transformer model, each layer transforms token or signal sequences into
hidden state vectors that form a structured **latent space**.
Across layers, representations typically progress from local surface features to
higher-level abstractions and contextual relationships.

This internal geometry helps connect different disciplines in several concrete
ways:

1. **Structural isomorphism across domains:** Many fields—mathematics,
   software engineering, biology, economics, and linguistics—share abstract
   structural motifs such as hierarchy, state transitions, dependency graphs,
   causality, and symmetry. Because latent representations encode functional and
   relational roles rather than raw domain notation, a pattern learned in one
   context can transfer to another.
2. **Shared conceptual neighbourhoods:** Concepts that play analogous roles in
   different systems can occupy nearby or structurally parallel regions in
   representation space, letting a model bridge terminology across fields without
   requiring explicit cross-disciplinary rules.
3. **Cross-modal alignment:** In multimodal systems, representations from text,
   audio spectrograms, images, or sensor streams are projected toward a shared
   or aligned space. Comparing representations across modalities
   helps link physical signals (such as acoustic waveforms or experimental
   measurements) with formal descriptions or scientific hypotheses.

![Killer whale acoustic spectrograms. Source:
ResearchGate](../images/whales.jpg)
Source: <https://www.researchgate.net/figure/Spectrograms-of-three-characteristic-killer-whale-sounds-sampling-rate-441-kHz_fig2_334744413>

### Practical Caveats

Geometric similarity in latent space is a powerful hypothesis-generation and
pattern-discovery tool, not automatic proof of identical meaning [cite: 1.1.3,
1.2.1]. Two clusters can look similar by statistical coincidence, multimodal
representations can still exhibit **modality gaps** (where different input
types remain partially separated in vector space), and decoding animal signals
still requires careful ethological ground truth so models do not project human
categories onto non-human behaviour.

[^umwelt]: An organism's subjective sensory and perceptual world.
