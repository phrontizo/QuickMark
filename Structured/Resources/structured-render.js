(function() {
  var code = document.querySelector('code');
  if (!code) return;
  var lang = (code.className.match(/language-(\w+)/) || [])[1] || '';
  var highlighted = code.innerHTML;
  try {
    // Highlighting a file of several megabytes blocks the preview for many seconds
    if (typeof hljs !== 'undefined' && lang && code.textContent.length <= 1000000) {
      highlighted = hljs.highlight(code.textContent, {language: lang}).value;
    }
  } catch(e) {}
  // Spans are only nested this deep in crafted files, and are repeated on every line below
  var depth = 0;
  highlighted = highlighted.replace(/<span[^>]*>|<\/span>/g, function(tag) {
    if (tag === '</span>') return depth-- > 10 ? '' : tag;
    return ++depth > 10 ? '' : tag;
  });
  var lines = highlighted.split('\n');
  if (lines.length > 0 && lines[lines.length - 1] === '') lines.pop();
  // An empty line keeps its newline, or it would be missing from copied text.
  // A highlight span can cover several lines (comments, block strings). Close the
  // open spans at the end of each line and reopen them on the next.
  var open = [];
  var rows = lines.map(function(line, i) {
    var prefix = open.join('');
    (line.match(/<span[^>]*>|<\/span>/g) || []).forEach(function(tag) {
      if (tag === '</span>') open.pop(); else open.push(tag);
    });
    return '<span class="line"><span class="line-number">' + (i + 1) + '</span>'
      + prefix + (line || '\n') + '</span>'.repeat(open.length) + '</span>';
  });

  // Laying out every line of a long file takes seconds, so leave out those off screen.
  // They still need their size, for the scroll bars.
  if (rows.length > 20000) {
    var texts = code.textContent.split('\n');
    var chunks = [];
    for (var i = 0; i < rows.length; i += 500) {
      var longest = texts.slice(i, i + 500).reduce(function(max, text) { return Math.max(max, text.length); }, 0);
      chunks.push('<span class="lines" style="contain-intrinsic-size:calc(' + longest + 'ch + 6em) '
        + Math.min(500, rows.length - i) * 1.5 + 'em">' + rows.slice(i, i + 500).join('') + '</span>');
    }
    rows = chunks;
  }
  code.innerHTML = rows.join('');
  code.classList.add('hljs');
  code.setAttribute('data-highlighted', 'yes');
})();
