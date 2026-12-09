import {EditorState, StateEffect, StateField, Annotation} from "@codemirror/state"
import {EditorView, Decoration, keymap, lineNumbers, highlightActiveLine, highlightActiveLineGutter, drawSelection} from "@codemirror/view"
import {defaultKeymap, indentWithTab} from "@codemirror/commands"
import {HighlightStyle, syntaxHighlighting, bracketMatching, indentOnInput} from "@codemirror/language"
import {searchKeymap, highlightSelectionMatches} from "@codemirror/search"
import {lintGutter, setDiagnostics} from "@codemirror/lint"
import {tags} from "@lezer/highlight"
import {elixir} from "codemirror-lang-elixir"

const remote = Annotation.define()
const choose = StateEffect.define()

const chosen = StateField.define({
  create() { return Decoration.none },
  update(lines, transaction) {
    lines = lines.map(transaction.changes)
    for (const effect of transaction.effects) {
      if (effect.is(choose)) {
        const {from, to} = effect.value
        const marks = []
        for (let line = from; line <= to; line++) marks.push(Decoration.line({class: "cm-chosen"}).range(transaction.state.doc.line(line).from))
        lines = Decoration.set(marks)
      }
    }
    return lines
  },
  provide: field => EditorView.decorations.from(field)
})

const highlight = HighlightStyle.define([
  {tag: [tags.keyword, tags.operatorKeyword, tags.definitionKeyword, tags.controlKeyword], color: "var(--keyword)"},
  {tag: [tags.string, tags.special(tags.string), tags.character], color: "var(--string)"},
  {tag: [tags.number, tags.integer, tags.float], color: "var(--number)"},
  {tag: [tags.function(tags.variableName), tags.function(tags.propertyName), tags.macroName], color: "var(--function)"},
  {tag: [tags.namespace, tags.className, tags.typeName], color: "var(--module)"},
  {tag: [tags.atom, tags.bool, tags.special(tags.name), tags.labelName, tags.attributeName], color: "var(--atom)"},
  {tag: [tags.comment, tags.docString, tags.docComment], color: "var(--comment)", fontStyle: "italic"}
])

const look = EditorView.theme({
  "&": {color: "var(--text)", backgroundColor: "var(--canvas)", height: "100%", fontSize: "13px"},
  ".cm-scroller": {fontFamily: "ui-monospace, SFMono-Regular, Menlo, monospace", lineHeight: "1.5"},
  ".cm-content": {caretColor: "var(--look)"},
  ".cm-cursor": {borderLeftColor: "var(--look)"},
  ".cm-gutters": {backgroundColor: "var(--panel)", color: "var(--muted)", border: "none"},
  ".cm-activeLine": {backgroundColor: "var(--hover)"},
  ".cm-activeLineGutter": {backgroundColor: "var(--hover)"},
  "&.cm-focused .cm-selectionBackground, .cm-selectionBackground, ::selection": {backgroundColor: "var(--selection)"},
  ".cm-chosen": {backgroundColor: "var(--selection)"}
})

export const Code = {
  mounted() {
    this.version = null
    this.file = null
    this.sending = false
    this.waiting = false
    this.timer = null
    this.cursorTimer = null

    this.view = new EditorView({
      parent: this.el,
      state: EditorState.create({
        doc: "",
        extensions: [
          lineNumbers(),
          highlightActiveLineGutter(),
          highlightActiveLine(),
          drawSelection(),
          bracketMatching(),
          indentOnInput(),
          highlightSelectionMatches(),
          lintGutter(),
          chosen,
          elixir(),
          syntaxHighlighting(highlight),
          look,
          keymap.of([...defaultKeymap, ...searchKeymap, indentWithTab]),
          EditorView.updateListener.of(update => this.changed(update))
        ]
      })
    })

    this.handleEvent("code:load", ({file, text, version, problems}) => {
      this.file = file
      this.version = version
      const current = this.view.state.doc.toString()
      if (current !== text) {
        const head = Math.min(this.view.state.selection.main.head, text.length)
        this.view.dispatch({changes: {from: 0, to: current.length, insert: text}, selection: {anchor: head}, annotations: remote.of(true)})
      }
      this.problems(problems)
    })
    this.handleEvent("code:problems", ({problems}) => this.problems(problems))
    this.handleEvent("code:select", ({line, end_line}) => {
      const doc = this.view.state.doc
      if (line > doc.lines) return
      const to = Math.min(end_line, doc.lines)
      const from = doc.line(line).from
      this.view.dispatch({effects: [choose.of({from: line, to}), EditorView.scrollIntoView(from, {y: "center"})], annotations: remote.of(true)})
    })
  },

  destroyed() { this.view.destroy() },

  changed(update) {
    const local = !update.transactions.some(transaction => transaction.annotation(remote))
    if (update.docChanged && local) {
      clearTimeout(this.timer)
      this.timer = setTimeout(() => this.send(), 450)
    }
    if (update.selectionSet && local && !update.docChanged && this.view.hasFocus) {
      clearTimeout(this.cursorTimer)
      this.cursorTimer = setTimeout(() => {
        const head = this.view.state.selection.main.head
        const line = this.view.state.doc.lineAt(head)
        this.pushEvent("cursor", {line: line.number, column: head - line.from + 1})
      }, 120)
    }
  },

  send() {
    if (this.sending) { this.waiting = true; return }
    this.sending = true
    this.pushEvent("code", {text: this.view.state.doc.toString(), version: this.version}, reply => {
      if (reply && reply.version) this.version = reply.version
      this.sending = false
      if (this.waiting) { this.waiting = false; this.send() }
    })
  },

  problems(problems) {
    const doc = this.view.state.doc
    const diagnostics = (problems || []).filter(problem => problem.line <= doc.lines).map(problem => {
      const line = doc.line(Math.max(1, problem.line))
      return {from: line.from, to: line.to, severity: problem.severity === "error" ? "error" : "warning", message: problem.message}
    })
    this.view.dispatch(setDiagnostics(this.view.state, diagnostics))
  }
}
