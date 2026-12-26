(function() {
  var code = document.querySelector('code');
  if (!code) return;
  var lang = (code.className.match(/language-(\w+)/) || [])[1] || '';
  var highlighted = code.innerHTML;
  try {
    if (typeof hljs !== 'undefined' && lang) {
      highlighted = hljs.highlight(code.textContent, {language: lang}).value;
    }
  } catch(e) {}
  var lines = highlighted.split('\n');
  if (lines.length > 0 && lines[lines.length - 1] === '') lines.pop();
  // A highlight span can cover several lines (comments, block strings). Close the
  // open spans at the end of each line and reopen them on the next.
  var open = [];
  code.innerHTML = lines.map(function(line, i) {
    var prefix = open.join('');
    (line.match(/<span[^>]*>|<\/span>/g) || []).forEach(function(tag) {
      if (tag === '</span>') open.pop(); else open.push(tag);
    });
    return '<span class="line"><span class="line-number">' + (i + 1) + '</span>'
      + prefix + line + '</span>'.repeat(open.length) + '</span>';
  }).join('');
  code.classList.add('hljs');
  code.setAttribute('data-highlighted', 'yes');
})();
