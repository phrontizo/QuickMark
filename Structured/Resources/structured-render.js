(function() {
  // Highlighting a file of several megabytes blocks the preview for many seconds
  var MAX_HIGHLIGHTED = 1000000;
  // Larger files show their first lines at once, and the rest when it is ready
  var MAX_IMMEDIATE = 50000, FIRST_PART = 20000;
  // Lines are added in blocks, and a few blocks at a time to keep the preview responsive
  var BLOCK_LINES = 500, BLOCKS_AT_ONCE = 10;

  var code = document.querySelector('code');
  if (!code) return;
  var lang = (code.className.match(/language-(\w+)/) || [])[1] || '';
  var source = code.textContent;
  // highlight.js looks for a YAML key from each word to the end of a line without punctuation
  var isSlowYaml = lang === 'yaml' && (source.match(/[\w*@ :()./-]+/g) || []).some(function(run) {
    return run.length > 10000 && run.split(' ').length > 1000;
  });
  var isHighlighted = typeof hljs !== 'undefined' && lang && source.length <= MAX_HIGHLIGHTED && !isSlowYaml;

  function escapeHtml(text) {
    return text.replace(/&/g, '&amp;').replace(/</g, '&lt;').replace(/>/g, '&gt;');
  }

  function highlight(text) {
    try {
      if (!isHighlighted) return escapeHtml(text);
      // The theme has no colour for punctuation, and JSON has more of it than anything else
      return hljs.highlight(text, {language: lang}).value
        .replace(/<span class="hljs-punctuation">([^<]*)<\/span>/g, '$1');
    } catch(e) {
      return escapeHtml(text);
    }
  }

  // The HTML of each line of the text
  function render(text) {
    // Spans are only nested this deep in crafted files, and are repeated on every line below
    var depth = 0;
    var highlighted = highlight(text).replace(/<span[^>]*>|<\/span>/g, function(tag) {
      if (tag === '</span>') return depth-- > 10 ? '' : tag;
      return ++depth > 10 ? '' : tag;
    });
    // WebKit takes quadratic time to wrap a very long word, such as embedded base64 or a
    // minified array of numbers, so allow a break about every 1000 characters. A word can
    // go through several tags and entities, and ends where WebKit can break it already:
    // at a space, and between "," and a bracket. Emoji, flags and accents stay whole.
    var run = 0;
    var parts = /((?:\s|,(?=[\[{]))+)|<[^>]*>|(?:&[^;]*;|\p{RI}{2}|(?!,[\[{])[^\s<&](?:\u200d[^\s<&]|[\p{M}\u{1f3fb}-\u{1f3ff}])*){1,100}/gu;
    highlighted = highlighted.replace(parts, function(part, gap) {
      if (gap) { run = 0; return part; }
      if (part[0] === '<') return part;
      if (run < 1000) { run += part.length; return part; }
      run = part.length;
      return '<wbr>' + part;
    });
    // Counted in the source, because a span that is open at the end is closed on a line of its own
    var texts = text.split('\n');
    if (texts[texts.length - 1] === '') texts.pop();
    var lines = highlighted.split('\n').slice(0, texts.length);
    // An empty line keeps its newline, or it would be missing from copied text.
    // A highlight span can cover several lines (comments, block strings). Close the
    // open spans at the end of each line and reopen them on the next.
    var open = [];
    return lines.map(function(line, i) {
      var prefix = open.join('');
      (line.match(/<span[^>]*>|<\/span>/g) || []).forEach(function(tag) {
        if (tag === '</span>') open.pop(); else open.push(tag);
      });
      return '<span class="line"><span class="line-number">' + (i + 1) + '</span>'
        + prefix + line + (texts[i] ? '' : '\n') + '</span>'.repeat(open.length) + '</span>';
    });
  }

  function renderAll() {
    var lines = render(source);
    if (lines.length <= BLOCK_LINES) {
      code.innerHTML = lines.join('');
      code.setAttribute('data-highlighted', 'yes');
      return;
    }

    // WebKit doesn't lay out blocks that are off screen (from Safari 18 on), but it needs
    // an estimate of their height for the scroll bar.
    var probe = document.createElement('span');
    probe.textContent = '0'.repeat(100);
    probe.style.cssText = 'position: absolute; white-space: pre';
    code.appendChild(probe);
    var number = code.querySelector('.line-number');
    var columns = Math.max(1, Math.floor(
      (code.clientWidth - (number ? number.offsetWidth : 0) - 28) / (probe.getBoundingClientRect().width / 100)));
    var texts = source.split('\n');
    var next = 0;
    (function addBlocks() {
      var html = '', end = Math.min(lines.length, next + BLOCK_LINES * BLOCKS_AT_ONCE);
      for (var from = next; from < end; from += BLOCK_LINES) {
        var rows = texts.slice(from, Math.min(from + BLOCK_LINES, lines.length)).reduce(function(sum, text) {
          return sum + Math.max(1, Math.ceil(text.length / columns));
        }, 0);
        html += '<span class="lines" style="contain-intrinsic-height:auto ' + rows * 1.5 + 'em">'
          + lines.slice(from, from + BLOCK_LINES).join('') + '</span>';
      }
      if (next === 0) code.innerHTML = html; else code.insertAdjacentHTML('beforeend', html);
      next = end;
      if (next < lines.length) setTimeout(addBlocks, 0);
      else code.setAttribute('data-highlighted', 'yes');
    })();
  }

  code.classList.add('hljs');
  // The width of the number column, set for the whole file so that the first part doesn't move
  code.style.setProperty('--digits', String(source.replace(/\n$/, '').split('\n').length).length);
  if (source.length <= MAX_IMMEDIATE) {
    renderAll();
  } else {
    var end = source.lastIndexOf('\n', FIRST_PART);
    code.innerHTML = render(source.slice(0, end > 0 ? end : FIRST_PART)).slice(0, BLOCK_LINES).join('');
    // Long enough for the first lines to be drawn
    setTimeout(renderAll, 50);
  }
})();
