.pragma library

var icons = {
  draft: String.fromCodePoint(0xF03EB),
  running: String.fromCodePoint(0xF051F),
  done: String.fromCodePoint(0xF012C),
  failed: String.fromCodePoint(0xF0159),
  cancelled: String.fromCodePoint(0xF073A),
  alert: String.fromCodePoint(0xF009A),
  plus: String.fromCodePoint(0xF0415),
  play: String.fromCodePoint(0xF040A),
  stop: String.fromCodePoint(0xF04DB),
  refresh: String.fromCodePoint(0xF0450),
  trash: String.fromCodePoint(0xF01B4),
  terminal: String.fromCodePoint(0xF018D),
  copy: String.fromCodePoint(0xF018F),
  reply: String.fromCodePoint(0xF045A),
  chevron: String.fromCodePoint(0xF0140),
  arrow: String.fromCodePoint(0xF0054),
  send: String.fromCodePoint(0xF048A),
  tag: String.fromCodePoint(0xF04F9),
  model: String.fromCodePoint(0xF06A9),
  effort: String.fromCodePoint(0xF029A),
  filter: String.fromCodePoint(0xF0232),
  close: String.fromCodePoint(0xF0156),
  radio: String.fromCodePoint(0xF043D),
  radioOn: String.fromCodePoint(0xF043E),
  check: String.fromCodePoint(0xF0131),
  checkOn: String.fromCodePoint(0xF0132),
  combined: String.fromCodePoint(0xF00F8),
  report: String.fromCodePoint(0xF0219)
}

// What a run can use; the daemon rejects anything else.
var models = ["claude-sonnet-5-5", "claude-opus-5-5"]
var efforts = ["low", "medium", "high", "xhigh", "max"]

// An investigation's name: its report's title, else its trace id, else when it started.
function name(item) {
  if (item.title || item.traceId) return item.title || item.traceId
  return item.startedAt ? Qt.formatDateTime(new Date(item.startedAt), "yyyy-MM-dd HH:mm") : "New investigation"
}

// An investigation's projects, and whether its runs may query any; "" for neither.
function projects(item) {
  const names = item.projects.join(", ")
  return !item.anyProject ? names : names ? names + ", any" : "any project"
}

// Whether an investigation's names, notes, alert or conversation contain query, ignoring case.
function matches(item, query) {
  if (!query) return true
  var texts = [item.title, item.traceId, item.projects.join(" "), item.notes, item.error]
  if (item.alert) texts.push(item.alert.summary, item.alert.body)
  item.messages.forEach(function(message) { texts.push(message.text, (message.commands || []).join("\n")) })
  return texts.join("\n").toLowerCase().indexOf(query.toLowerCase()) >= 0
}

function ago(timestamp) {
  var minutes = Math.round((Date.now() - timestamp) / 60000)
  if (minutes < 1) return "just now"
  if (minutes < 60) return minutes + "m ago"
  if (minutes < 1440) return Math.round(minutes / 60) + "h ago"
  return Math.round(minutes / 1440) + "d ago"
}

function duration(ms) {
  var seconds = Math.round(ms / 1000)
  return seconds < 60 ? seconds + "s" : Math.floor(seconds / 60) + "m " + (seconds % 60) + "s"
}

// Splits markdown into its heading lines, its fenced code and the text between
// them, so a heading can be drawn at the body's size in its own colour, and code
// in the body's font.
function blocks(markdown) {
  var result = []
  var body = []
  var code = []
  // The open fence's marker, or "" outside one.
  var fence = ""
  function flush() {
    if (body.join("").trim()) result.push({ heading: false, code: false, text: body.join("\n") })
    body = []
  }
  markdown.split("\n").forEach(function(line) {
    if (fence) {
      if (line.trim().indexOf(fence) === 0) {
        result.push({ heading: false, code: true, text: code.join("\n") })
        code = []
        fence = ""
      } else {
        code.push(line)
      }
      return
    }
    var open = /^[ \t]*(```|~~~)/.exec(line)
    var heading = /^#{1,6}[ \t]+(.+?)[ \t]*#*[ \t]*$/.exec(line)
    if (open) {
      flush()
      fence = open[1]
    } else if (heading) {
      flush()
      result.push({ heading: true, code: false, text: heading[1] })
    } else {
      body.push(line)
    }
  })
  flush()
  // An unclosed fence runs to the end.
  if (fence) result.push({ heading: false, code: true, text: code.join("\n") })
  return result
}

// Turns markdown's inline code and bare URLs into coloured text in the body's font:
// Qt draws code spans in its own fixed font, larger than the body, and links in the
// application palette's blue, ignoring Text.linkColor.
// A [text](https://...) link is clickable and coloured; a bare URL is only coloured.
// ponytail: matches a run of backticks to the next equal run, without CommonMark's
// space stripping, and a link URL without parentheses; parse properly if spans
// render wrong.
function literals(markdown, color) {
  var pattern = /(`+)([\s\S]+?)\1(?!`)|\[([^\]]+)\]\((https?:\/\/[^\s)]+)\)|https?:\/\/[^\s<>]*[^\s<>.,;:!?)'"]/g
  return markdown.replace(pattern, function(match, ticks, code, label, url, offset, text) {
    // ASCII punctuation as entities, so markdown and HTML inside the span stay
    // literal, and a bare URL is not linked.
    var literal = (ticks ? code : label || match).replace(/[!-\/:-@\[-`{-~]/g, function(c) { return "&#" + c.charCodeAt(0) + ";" })
    var span = '<span style="color:' + color + '">' + literal + "</span>"
    var html = url ? '<a href="' + url.replace(/&/g, "&amp;").replace(/"/g, "&quot;") + '">' + span + "</a>" : span
    // Qt drops a list item or quote whose first inline is HTML: lead with a
    // zero-width space (docs/issues.md).
    var line = text.slice(text.lastIndexOf("\n", offset - 1) + 1, offset)
    return /^[ \t]*(>[ \t]*|([-*+]|\d{1,9}[.)])[ \t]+)+$/.test(line) ? "​" + html : html
  })
}

function escapeHtml(text) {
  return text.replace(/&/g, "&amp;").replace(/</g, "&lt;").replace(/>/g, "&gt;")
}

// A line's inline markdown as HTML: code spans, [text](url) links, bare URLs,
// **bold** and *italic*. Code and links become placeholders first, so their
// text stays literal.
function inlineHtml(text) {
  var held = []
  function hold(html) {
    held.push(html)
    return "\u0000" + (held.length - 1) + "\u0000"
  }
  var pattern = /(`+)([\s\S]+?)\1(?!`)|\[([^\]]+)\]\((https?:\/\/[^\s)]+)\)|https?:\/\/[^\s<>]*[^\s<>.,;:!?)'"]/g
  var html = escapeHtml(text.replace(pattern, function(match, ticks, code, label, url) {
    if (ticks) return hold("<code>" + escapeHtml(code) + "</code>")
    var href = escapeHtml(url || match).replace(/"/g, "&quot;")
    return hold('<a href="' + href + '">' + escapeHtml(label || match) + "</a>")
  }))
  html = html.replace(/\*\*(?=\S)([\s\S]*?\S)\*\*/g, "<strong>$1</strong>")
  html = html.replace(/(^|[^*\w])\*(?=[^\s*])([^*]*?[^\s*])\*(?![*\w])/g, "$1<em>$2</em>")
  return html.replace(/\u0000(\d+)\u0000/g, function(match, index) { return held[Number(index)] })
}

// A pipe table row's cells.
function cells(line) {
  return line.trim().replace(/^\|/, "").replace(/\|$/, "").split("|").map(function(cell) { return cell.trim() })
}

// Markdown as an HTML fragment, for pasting as rich text: headings, paragraphs,
// lists nested by indent, fenced code, pipe tables and inline markdown.
// ponytail: the report's subset, not CommonMark; no quotes, rules or lazy
// continuations of a list after a blank line.
function html(markdown) {
  var out = []
  var text = []
  // Open lists, innermost last.
  var lists = []
  // Whether a blank line came since the last text.
  var blank = false
  var lines = markdown.split("\n")
  function flush() {
    if (text.length) out.push(lists.length ? inlineHtml(text.join(" ")) : "<p>" + inlineHtml(text.join(" ")) + "</p>")
    text = []
  }
  function close(indent) {
    while (lists.length && lists[lists.length - 1].indent > indent)
      out.push("</li></" + lists.pop().tag + ">")
  }
  for (var i = 0; i < lines.length; i++) {
    var line = lines[i]
    var fence = /^[ \t]*(```|~~~)/.exec(line)
    var heading = /^(#{1,6})[ \t]+(.+?)[ \t]*#*[ \t]*$/.exec(line)
    var item = /^([ \t]*)([-*+]|\d{1,9}[.)])[ \t]+(.*)$/.exec(line)
    var table = /^[ \t]*\|/.test(line) && i + 1 < lines.length && /^[ \t]*\|?[ \t]*:?-+:?[ \t]*(\|[ \t]*:?-+:?[ \t]*)*\|?[ \t]*$/.test(lines[i + 1])
    if (fence || heading || table || (!item && !line.trim()) || (!item && blank && !/^[ \t]/.test(line))) {
      flush()
      if (line.trim() || !lists.length)
        close(-1)
    }
    if (fence) {
      var code = []
      for (i++; i < lines.length && lines[i].trim().indexOf(fence[1]) !== 0; i++)
        code.push(lines[i])
      out.push("<pre><code>" + escapeHtml(code.join("\n")) + "</code></pre>")
    } else if (heading) {
      var level = heading[1].length
      out.push("<h" + level + ">" + inlineHtml(heading[2]) + "</h" + level + ">")
    } else if (table) {
      var row = function(line, tag) {
        return "<tr>" + cells(line).map(function(cell) { return "<" + tag + ">" + inlineHtml(cell) + "</" + tag + ">" }).join("") + "</tr>"
      }
      var rows = ["<table>", "<thead>" + row(line, "th") + "</thead>", "<tbody>"]
      for (i += 2; i < lines.length && /^[ \t]*\|/.test(lines[i]); i++)
        rows.push(row(lines[i], "td"))
      i--
      out.push(rows.concat(["</tbody>", "</table>"]).join("\n"))
    } else if (item) {
      flush()
      var indent = item[1].replace(/\t/g, "    ").length
      var tag = /\d/.test(item[2]) ? "ol" : "ul"
      close(indent)
      var top = lists[lists.length - 1]
      if (top && top.indent === indent && top.tag !== tag)
        out.push("</li></" + lists.pop().tag + ">")
      top = lists[lists.length - 1]
      if (top && top.indent === indent) {
        out.push("</li><li>")
      } else {
        lists.push({ indent: indent, tag: tag })
        out.push("<" + tag + "><li>")
      }
      text.push(item[3])
    } else if (line.trim()) {
      text.push(line.trim())
    }
    blank = !line.trim()
  }
  flush()
  close(-1)
  return out.join("\n")
}
