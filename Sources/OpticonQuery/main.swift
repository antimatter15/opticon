// `OpticonQuery --sql "<statement>" [--storage <folder>] [--max-rows <n>]`: one read-only
// statement on Opticon's index, its rows printed: what `Opticon --sql` does (`AgentCommand`),
// in a program that is only that. An agent asks dozens of statements, each a new process, and
// the app's own program takes some ten milliseconds to load before it runs a line; this one,
// two or three. The other files here are links to the app's own (Sources/Opticon/Index): the
// index as SQL reads it needs nothing else of the app.
AgentCommand.sql()
