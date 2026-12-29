# Search by meaning: feasibility

**Status:** Proposal for the go or no-go decision (S-02). Nothing here is built.
**Date:** 2026-12-29

## Recommendation

**Go, as an optional download, after one measurement on real devices.** Use the text-only
EmbeddingGemma 2 (270M) and keep keyword search as the default and the fallback.

The reason is how little it adds: `litertlm-android` 0.21.0, which the app already ships,
contains `EmbeddingEngine` (seen in the library's classes), so no new runtime is needed. The
model is 165 MB and Apache-2.0.

**No-go** if, on the slower test device, it cannot stay under the limits below.

## What the app does today

Notes are searched with an SQL text match, and memories are scored by the words they share
with the question. Neither finds "car repair" when the note says "garage appointment".

## Options

| | Keyword search with SQLite FTS5 | EmbeddingGemma 2, text 270M | EmbeddingGemma 300M | Gecko 110M | multilingual-e5-small |
|---|---|---|---|---|---|
| Finds other words with the same meaning | No | Yes | Yes | Yes | Yes |
| Download | None | 165 MB [1] | 179 MB at 256 tokens [2] | 114 MB at 256 tokens [3] | Not checked; community conversions only [4] |
| Licence | Public domain | Apache-2.0 [1] | Gemma terms; download needs an account [2] | Apache-2.0 [3] | MIT [5] |
| Languages | Any with spaces; the trigram tokenizer also covers the others, from 3 characters [6] | 100+, not equally good [7] | 100+ [8] | English only [3] | About 100 [5] |
| Memory on Android | Negligible | 334 MB on CPU [1] | Not found | 126 MB on CPU at 256 tokens [3] | Not found |
| Time for one text | Not measured | 27 ms on CPU at 128 tokens [1] | Not found | 148 ms on CPU at 256 tokens [3] | Not found |
| Extra runtime | None | None | LiteRT | LiteRT or the RAG library | LiteRT and a conversion |

The published times come from a Galaxy S26 Ultra [1] and a Galaxy S23 Ultra [3]. Expect a
mid-range phone to be slower. The EmbeddingGemma 2 figures are for text with the larger 740M
file, so the text-only file may need less. Memory is for the whole benchmark process.

Gecko is smaller, but works in English only. The two others need a second runtime and give no
clear gain.

## Memory beside Gemma

The assistant's model already takes most of what a phone can spare, so the two must not be
loaded together. Embed new and changed notes while the assistant is idle, in small batches,
then close the engine. A search needs one short embedding of the question; when the assistant
is loaded and memory is low, use keyword search and say nothing.

## Storing vectors

- A new table: item kind, item id, model version, content hash and vector. It is derived data:
  leave it out of exports, and rebuild it when the hash or the model version changes.
- 256 of the 768 dimensions take 1 KB per item [1], and quality stays close to the full size
  [7]. 5,000 items are 5 MB.
- Compare with every vector in Dart, off the UI isolate. At this size no vector extension
  should be needed.
- Long notes are split, and the best part decides the score.
- Deleting an item for good must delete its vectors in the same transaction.
- Sensitive memories follow the same rules as in keyword retrieval.

## Not measured

Nothing was run for this note. Before S-03, measure on the test phone and tablet:

| Measurement | Limit for a go |
|---|---|
| Embedding one question, model already open | 300 ms |
| Opening the model | 2 s |
| Added memory while the assistant is loaded | The app is not killed in ten searches in a row |
| Embedding 500 notes | 5 minutes, without slowing the UI |
| Right note in the top three, on 30 written examples | At least 8 more than keyword search |

The limits are proposals. The last row matters most: if keyword search does nearly as well on
the user's own kind of notes, the download is not worth it.

## Sources

Read on 2026-12-29.

1. <https://huggingface.co/litert-community/embeddinggemma-2-740m-litert-lm>, which also lists
   the 270M text model; API: <https://developers.google.com/edge/litert-lm/embedding_models>
2. <https://huggingface.co/litert-community/embeddinggemma-300m> (file list and licence tag; the
   model card itself needs an account and was not read)
3. <https://huggingface.co/litert-community/Gecko-110m-en>
4. <https://huggingface.co/models?search=multilingual-e5-small&library=tflite>
5. <https://huggingface.co/intfloat/multilingual-e5-small>
6. <https://sqlite.org/fts5.html>
7. <https://huggingface.co/google/embeddinggemma-2>
8. <https://ai.google.dev/gemma/docs/embeddinggemma/model_card>
