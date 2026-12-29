# What this is and isn't

Synthetic Mind is an experimental simulation. It is not a brain model and does
not have human-level intelligence.

**It is designed to** match visual patterns, learn from a few labeled examples,
and form weighted associations.

**It does not** understand, reason, use language or have experiences. "House" is
a label attached to a pattern and some links.

**It simplifies Kurzweil's theory.** He proposes roughly 300 million pattern
recognizers that learn at every level. Here there are far fewer, and the pixel,
edge and shape layers are hand-designed; only objects and concepts are learned.
The theory itself is debated, so a working simulation is not evidence for it.

**It is meant for simple drawings and icons.** Photos will show edges and some
shapes, but usually won't be recognized reliably. Recognition has only been
measured on variants of the project's own line drawings.

**It compares arrangements of shapes, nothing more.** It cannot use color or
texture, does not handle large rotations, finds at most one of each concept per
picture, and will confuse different things built from the same shapes in the same
places.

**Partly hidden drawings are usually missed.** Without a hint, it recognized 19
to 25% of them; with the right expectation, 45 to 53%. A wrong expectation misled
it in 3 to 5% of cases.

**Associations record co-occurrence, not meaning.** "House" and "door" become
linked because they were active within seconds of each other, for no other reason.

**Top-down expectation can bias recognition.** It is capped and requires some
evidence from the input, but it can still tip an ambiguous image the wrong way.

**The 3D view is an illustration.** The wave through the layers is slowed down and
weak activity is brightened so that it can be seen. The glow and pulses follow
the engine's values, but their timing is not the engine's timing.
