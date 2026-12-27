import 'dart:io';
import 'package:intl/intl.dart';
import 'package:puredartlua/lua/visitors/runtime/base.dart';
import 'package:puredartlua/lua/visitors/runtime/luaobject.dart';
import 'package:puredartlua/lua/visitors/visitor.dart';

import 'prism.dart' as prism;

typedef SidebarDetails = Map<String, List<String>>;
typedef SidebarContent = Map<String, SidebarDetails>;

/// This class builds a single-page html webpage
/// from the documentation of all the global variables
/// in a provided runtime implementation.
/// See [generateDocs].
class LuaAutoDoc {
  /// Build &lt;a&gt; tag hrefs from deeply nested lua tables.
  final List<String> _anchorPath = [];

  /// Maps lua ids to anchor tags for the sidebar.
  final Map<String, String> _anchors = {};

  /// Avoid cycles by marking an object as visited.
  final Map<LuaObject, bool> _visited = {};

  /// The custom js script contents.
  final String js;

  /// The custom css script contents.
  /// Each lua entry will have a <h3></h3>
  /// tag pair and a css class with which
  /// to identify the lua object type for
  /// further styling.
  ///
  /// Lua objects or tables will have the
  /// css class "lua-table".
  ///
  /// Lua functions will have the
  /// css class "lua-func".
  ///
  /// All other lua variables (fields and globals)
  /// will have the css class "lua-field".
  final String css;

  /// The title which will appear on the webpage.
  final String title;

  /// The optional logo path to use while rendering the doc.
  final String? logo;

  /// The optional version text will appear next to the title.
  final String? version;

  /// Optional callback to wrap the <main> element [String] contents.
  /// This way you can prepend or append other HTML elements
  /// without breaking the document structure.
  final String Function(String)? wrapMainHtml;

  /// Optional date time of document generation.
  /// If this is set, datetime will appear in the html output
  /// formatted using the intl package DateFormat specification:
  /// https://pub.dev/documentation/intl/latest/intl/DateFormat-class.html
  final String? dateTimeFormat;

  /// Optional flag to move the index into a sidebar on the page
  /// that sticks to the reader's screen while they scroll.
  /// This will also remove the floating carrot button
  /// that normally takes the user to the top of the page where the index
  /// was.
  ///
  /// The header information for the doc generation (title, version, date)
  /// will be place in a toolbar at the top.
  final bool showSidebarIndex;

  /// Optional flag (default: false). If set to true, every function and object
  /// to be documented will include its known static type information next to
  /// its label. Functions will include a return type and function parameters
  /// will also include their type information.
  final bool showStaticTypeInfo;

  /// Optional flag (default: null). If non-null and [showStaticTypeInfo] is
  /// true, then when the user hovers over the types in function signatures,
  /// additional text will display to provide helpful hints to the reader.
  final StaticTypeTips? typeTips;

  /// Construct an autodoc instance with [title] and [version]
  /// subtext. By default [showDateTime] is false. If set to true,
  /// a datetime stamp stub will appear near the title of the ToC.
  /// By default both [js] and [css] use [prism.js] and [prism.css]
  /// contents respectively. You can replace these and they will
  /// populate the output HTML <script></script> and <style></style>
  /// tags with their corresponding contents.
  LuaAutoDoc(
    this.title, {
    this.logo,
    this.version,
    this.dateTimeFormat,
    this.showSidebarIndex = false,
    this.js = prism.js,
    this.css = prism.css,
    this.showStaticTypeInfo = false,
    this.typeTips,
    this.wrapMainHtml,
  });

  String head(String title) {
    return '''
          <head>
            <meta charset="UTF-8">
            <meta name="viewport" content="width=device-width, initial-scale=1">
            <title>$title</title>
            <style>$css</style>
          </head>
          ''';
  }

  String html(String title, String body, SidebarContent sidebarContent) {
      final String sidebarOrFloater = switch(showSidebarIndex) {
        true => sidebar(sidebarContent),
        false => '<div id="floater">Top ▲</div>',
      };

      return '''
            <!DOCTYPE html>
            <html lang="en">
              ${head(title)}
              <body>
                ${header(title)}
                $sidebarOrFloater
                ${mainContent(body)}
                ${scripts()}
              </body>
            </html>
            ''';
  }

  String header(String name) {
    final String logoHtml = switch(logo) {
      null => '',
      final String s => '<img src="$s" class="logo"></img>'
    };

    final String btnMenu = switch(showSidebarIndex) {
      true => '''
              <button class="menu-toggle" onclick="document.body.classList.toggle('menu-open')">
              ☰
              </button>
              ''',
      false => '',
    };

    final String fmtdate = DateFormat(dateTimeFormat).format(DateTime.now());
    final String clss = switch(showSidebarIndex) {
      true => "header fixed",
      false => "header"
    };

    return '''
          <header class="$clss">
            $btnMenu
            <a class="header-name" href="#">$title</a>
            ${version != null? '<span class="header-version">$version</span>' : ''}
            ${dateTimeFormat != null? '<span class="header-datetime">Generated $fmtdate</span>': ''}
            $logoHtml
          </header>
          ''';
  }

  String makeSidebarDetails(String parent, List<String> children) {
    final String navchildren =
      children.map((e) {
        return switch(_anchors.containsKey(e)) {
          true => '<a href="#${_anchors[e]!}">$e</a>',
          false => e,
        };
    }).join('\n');

    return '''
          <details>
            <summary>$parent</summary>
            <div class="nav-children">
              $navchildren
            </div>
          </details>
          ''';
  }

  /// Sidebar group content IS sorted alphabetically.
  String makeSidebarGroup(String heading, SidebarDetails content) {
    final List entries = content.entries.toList();

    // Sort sidebar content by name alphabetically.
    entries.sort((a, b) => a.key.compareTo(b.key));

    final details = entries.map((e) => makeSidebarDetails(e.key, e.value)).join('\n');

      return '''
            <div class="nav-group">
              <div class="nav-heading">$heading</div>
              $details
            </div>
            ''';
    }

  /// Sidebar groups are not sorted alphabetically.
  /// They should be placed exactly how the user can best
  /// find resources.
  String sidebar(SidebarContent groups) {
    final List entries = groups.entries.toList();
    final navgroups = entries.map((e) => makeSidebarGroup(e.key, e.value)).join('\n');

    return '''
          <div class="backdrop" onclick="document.body.classList.remove('menu-open')"></div>
          <aside class="sidebar" id="sidebar">
            <div class="sidebar-search">
              <input id="search" type="search" placeholder="Search...">
            </div>
            <nav>
              $navgroups
            </nav>
          </aside>
          ''';
  }

  String mainContent(String body) {
    body = wrapMainHtml?.call(body) ?? body;
    return '''
          <main class="content">
            <div class="breadcrumbs"></div>
            $body
          </main>
          ''';
  }

  String scripts() {
    final String sidebar;
    if(showSidebarIndex) {
      sidebar = '''
                  document.querySelectorAll('.sidebar a').forEach(link => {
                    link.addEventListener('click', () => {
                      document.body.classList.remove('menu-open');
                    });
                  });
                ''';
    } else {
      sidebar = '''
                const f = document.getElementById('floater');

                f.addEventListener('click', () => {
                  window.location.href = '#';
                });

                window.addEventListener('scroll', () => {
                  f.classList.toggle('show', window.scrollY > 0);
                });
                ''';
    }

    return '''
          <script>
            $sidebar
          </script>
          <script>
            $js
          </script>
          ''';
  }

  /// Given a [runtime] implementation and an [outDir],
  /// collects the global variables and extracts their [LuaDoc]
  /// information while traversing lua objects and their properties.
  /// The html will contain [js] and [css] markup to prettify the
  /// document.
  ///
  /// The file will be generated at "[outDir]/index.html".
  ///
  /// Additional sidebar entries [prefix[]] can be prepended
  /// before the generated "API Reference" sections.
  ///
  void generateDocs(BaseRuntime runtime, {
    required String outDir,
    SidebarContent? prefix,
  }) {
    /// Sorts content alphabetically.
    final sortedIndex =
        [...runtime.global.vars.entries
            .where(
              // Omit _ENV and _G.
              // Otherwise docs produce cycles that mess up the html output.
              (e) => ![runtime.globalEnv, runtime.globalG].contains(e.value),
            )
            .where((e) => e.value.doc?.category != null)
        ]..sort((a, b) => a.key.compareTo(b.key));

    final SidebarContent sidebar = prefix ?? {};

    final SidebarDetails api = sidebar.putIfAbsent('API Reference', () => {});
    String body = '';

    /// Visit each object and construct categories for the index listing.
    for (var MapEntry(:key, :value) in sortedIndex) {
      if (value.doc?.noHtml ?? true) continue;

      final String k = value.doc?.category ?? 'Other';
      if (!api.containsKey(k)) {
        api[k] = [];
      }

      api[k]!.add(key);

      /// Visit and inspect the lua object for doc configurations.
      /// The return string will decorated html.
      body +=
        luaObj2Html(
          key,
          value.deref(),
          showTypes: showStaticTypeInfo,
          typeTips: typeTips
        );
    }

    /// Finally, write out the document on disk.
    final out = '$outDir/index.html';
    File(out).writeAsStringSync(html(title, body, sidebar));
  }

  /// Deeply nested tables will have their paths preserved
  /// to construct anchor tags. This will also return the current
  /// anchor tag string value.
  ///
  /// See [popPath].
  String pushPath(String label) {
    _anchorPath.add(label);
    return _anchors.putIfAbsent(label, () => _anchorPath.join('.'));
  }

  /// Removes the last id from the anchor path stack.
  /// Returns the anchor tag string value of the updated path.
  String popPath() {
    if (_anchorPath.isNotEmpty) {
      _anchorPath.removeLast();
    }

    return _anchorPath.join('.');
  }

  String link(StaticType type) => '<a href="#${type.id}">${type.id}</a>';

  /// If the object's storage is a primitive value, then
  /// it tries to visit [LuaDoc.keyValueHtml]. If it is not excluded
  /// via [LuaDoc.exclude], then it will render out to html.
  /// If the object's storage is that of a function or a table,
  /// then fields will also be visited and [pushPath] update the
  /// new anchor tag. After visiting, [popPath] is called to restore
  /// the previous depth information. The end result is a [String]
  /// of decorated html for the autodoc.
  String luaObj2Html(
    String title,
    LuaObject luaObj,
    {
      LuaObject? parent,
      bool showTypes = false,
      StaticTypeTips? typeTips,
    }
  ) {
    if (_visited.containsKey(luaObj) || (luaObj.doc?.noHtml ?? false)) {
      return '<i>Points to</i>&nbsp;${luaObj.id}&nbsp;<br/>';
    }

    _visited[luaObj] = true;

    String content = '';
    String header = '';
    bool newSection = false;

    final String dot = switch (parent) {
      null => '',
      _ => '.',
    };

    final String attr = switch(luaObj.attr) {
      final String s => ' <$s> ',
      _ => '',
    };

    if(_anchorPath.isEmpty) {
      header += '<section class="lua-def">';
      newSection = true;
    }

    if (luaObj.skipSemanitcs || (luaObj.isTable && luaObj.isNotFunc)) {
      final String anchor = pushPath(title);

      final String tableTypeInfo = switch(showTypes) {
        false => 'table$attr',
        true => luaObj.staticTypeInfo.keyword,
      };

      final String xtends = switch(showTypes) {
        false => '',
        true => switch(luaObj.staticTypeInfo.isSubtype) {
          false => '',
          true => ' <i>extends</i> ${luaObj.staticTypeInfo.xtends.map(link).join(',')}',
        }
      };

      // TODO: if not using types, we should show attribute info
      // final String tableTypeInfo = 'table$attr';

      header += '<a id="$anchor"></a>';
      header +=
          '''
          <h3 class="lua-table">
          <a href="#$anchor"class="lua-name">$title</a> $tableTypeInfo$xtends
          </h3>
          ''';

      content += '<ul class="lua-entries">';
      final entries = luaObj.fields?.entries.toList() ?? [];

      // Sort entries alphabetically.
      entries.sort((a, b) => a.key.toString().compareTo(b.key.toString()));

      giveHeader(String id, String content) {
        final String anchor = pushPath(id);

        final String out = '''
              <a id="$anchor"></a>
              <h3 class="lua-table">
              <a href="#$anchor">.$id</a>
              </h3>
              $content
              ''';

        popPath();
        return out;
      }

      for (var MapEntry(:key, :value) in entries) {
        render(LuaObject obj) => switch(luaObj.doc?.keyValueHtml) {
            final String Function(Object) f => giveHeader(obj.id, f(obj.id)),
            _ => luaObj2Html(
              key.toString(),
              obj.deref(),
              parent: luaObj,
              showTypes: showTypes,
              typeTips: typeTips
              )
          };

        final String valueStr = switch (value) {
          final LuaObject obj => render(obj.deref()),
          _ => '',
        };
        content += valueStr;
      }
      if(entries.isEmpty) {
        content += '<i>No Entries Captured By Autodoc</i>';
      }
      content += '</ul>';
      popPath();

    } else if (luaObj.isFunc) {
      if (luaObj.funcDef != null) {
        final String anchor = pushPath(title);
        final FuncExpr def = luaObj.funcDef!;
        header += '<a id="$anchor"></a>';

        final String ret =  def.returnHtml(withType: showTypes, tips: typeTips);
        final String args = def.argsHtml(withType: showTypes, tips: typeTips);

        header +=
            '''
            <h3 class="lua-func">
              <a href="#$anchor">${def.id}</a>
              <div class="lua-type">$args$ret</div>
            </h3>
            ''';
        popPath();
      } else if (luaObj.isCallable || luaObj.isFunc) {
        content += '<i>Callable</i>';
      }
    } else {
      final String anchor = pushPath(title);

      final String typeInfo;

      if(!showTypes) {
        typeInfo = '';
      } else {
        final t = luaObj.staticTypeInfo;
        final a = _anchors[t.fqn];

        if(a == null) {
          typeInfo = t.html(typeTips);
        } else {
          typeInfo = '<a href="#$a">${t.html(typeTips)}</a>';
        }
      }

      final Object? value = luaObj.value;
      header +=
          '''
          <a id="$anchor"></a>
          <h3 class="lua-field">
            <a href="#$anchor">$dot$title$attr</a>
            <div class="lua-type">$typeInfo</div>
          </h3>
          ''';

      if (value != null) {
        /// Non-null values with a parent must pass the exclusion
        /// filter.
        if (!(parent?.doc?.exclude?.call(luaObj.id) ?? false)) {
          final stub = parent?.doc?.keyValueHtml?.call(luaObj.id) ?? '';
          if (stub.isNotEmpty) {
            content += '<div class="lua-doc">$stub</div>';
          }
        }
      }
      popPath();
    }

    if (luaObj.doc?.includeHtml ?? false) {
      // Opinionated styling:
      // Prepend a table's fields and methods
      // with the doc html.
      // Otherwise, append doc html after values
      // and functions.
      content = switch (luaObj.isTable) {
        true => '${luaObj.doc!.html}$content',
        false => '$content${luaObj.doc!.html}',
      };

      content = '<div class="lua-doc">$content</div>';
    }

    if(newSection) {
      content += '</section>';
    }

    return '$header$content';
  }
}
