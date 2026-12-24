
// Based off of Kotlin's reindent("") case:
// https://github.com/JetBrains/kotlin/blob/2.5.0/libraries/stdlib/src/kotlin/text/Indent.kt#L70
extension StringIndent on String {
  String trimIndent() {
    final lines = split('\n');
    final ls = lines
        .where((line) => line.trim().isNotEmpty)
        .map((line) => line.length - line.trimLeft().length);

    if(ls.isEmpty) return this;

    final minIndent = ls.reduce((a, b) => a < b ? a : b);

    return lines
      .map(
        (line) => switch(line.trim().isEmpty) {
          true => '',
          _ => line.substring(minIndent)
        }
      )
      .join('\n')
      .trim();
  }
}

String infoblock(String title, String type, String content) {
  return '''
        <div class="info-block $type">
          <p class="info-block-title">$title</p>
          <p>$content</p>
        </div>
        ''';
}

String codeblock(String content) => '<pre><code class="language-lua">${content.trimIndent()}</code></pre>';

String note(String content) => infoblock('Note', 'note', content);
