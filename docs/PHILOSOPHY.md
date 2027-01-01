# Designing Marvin

Marvin is a game-first systems language. The goal is to keep the control you have
in C and make the common parts of building a game easier to write, measure and
debug. A programmer should be able to start with a window and a loop, ship a
small game that way, or build their own engine.

## Keep costs visible

A reader should be able to tell where memory comes from, how long it lives,
when data gets copied and where the CPU waits for the GPU. Give a programmer
a way to supply storage and reuse it across frames. Document the lifetime of
borrowed data. Call out blocking operations and hidden work in convenience APIs.

## Let the game own its data

A few structs and arrays are a good starting point. One game may want a list
of complete actors. Another may want positions and velocities in separate
arrays so the CPU can process eight particles together. Both should be easy
to express. A library can support either layout without deciding how the
game organises its world or schedules its frame.

The same applies to files. A room editor might need three numbers and a name
per line. Give it good slices, number parsing, formatting and useful errors
with source locations. Let the author choose the grammar and versioning.
A new language feature should earn its place across several such problems.

## Make ordinary code fast and explain the limits

Start with the loop a programmer would naturally write. Preserve its behaviour
when buffers overlap, a length is odd, or a floating-point value is unusual.
When a faster path needs a condition, prove it or check it and keep a correct
fallback. Make the compiler explain its choices.

Measure the result with representative data, a reference implementation and
a correctness check. Separate compiler time, kernel time and whole-frame
time. A faster particle update only helps a game to the extent that update
was consuming its frame budget.

## Provide building blocks and keep escape routes open

Put reusable platform work in the native standard library. Keep game rules,
asset conventions and engine architecture in the project. Preserve direct C
interop for libraries a team already trusts. Weigh each new dependency against
the build, packaging and debugging work it brings to every target.

## Design for someone writing by hand

Prefer predictable syntax, short edit-build-run cycles, precise diagnostics
and examples that fit on a screen. Use the same compiler information for
the command line, editor and automated tools. A useful test for a proposal is
whether someone can explain the generated work and fix a mistake without
reading the compiler.
