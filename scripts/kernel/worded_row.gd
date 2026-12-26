class_name WordedRow
extends RefCounted
## A row of a table whose player text the translation table mirrors (data/words/words.csv).

## Its line's key, from DataRepository.key_words; "" for a row the manifest did not key.
var words_key := ""


## The cell of `column` as the kernel hands it on: a message under the row's key, worded by the
## screens with `params` in its placeholders; the cell itself for an empty one or a row with no key.
func said(column: String, cell: String, params: Dictionary = {}) -> Variant:
	return cell if words_key == "" or cell == "" else Msg.make(words_key + "." + column, params)


## What the reasons of the effect ops in `column` stand under (EventEffects.apply's `line`).
func line_of(column: String) -> String:
	return "" if words_key == "" else words_key + "." + column
