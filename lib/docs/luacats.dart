import 'package:intl/intl.dart';
import 'package:puredartlua/lua/visitors/runtime/base.dart';
import 'package:puredartlua/lua/visitors/runtime/luaobject.dart';

/// Given an environment of global variables,
/// provided by your [runtime] implementation,
/// visit each variable and for each variable
/// visit each field. Read the type information
/// and generate luaCATS code. This generated
/// code must sufficie to import into IDEs and make
/// available all of the type information for lua
/// coders.
String generateLuaCats(BaseRuntime runtime) {
  /// Removes lua environment variables we're not interested in.
  final index =
      [...runtime.global.vars.entries
          .where(
            // Omit _ENV and _G.
            // Otherwise docs produce cycles that mess up the html output.
            (e) => ![runtime.globalEnv, runtime.globalG].contains(e.value),
          )
      ];

  Map<StaticType, bool> visited = {};

  final lua = index
    .map((e) => _visit(e.value, visited))
    .where((e) => e.isNotEmpty)
    .join('\n');

  final String date =  DateFormat.yMMMMd().format(DateTime.now());
  final String prelude =
  '''
  \n--- Generated on $date.
  ''';

  return '---@meta$prelude$lua';
}

/// If [v] is present in [c], returns true.
/// Else, [c] adds [v] as a key and returns true.
/// This prevents multiple definitions of the same type.
bool cached(Map<StaticType, bool> c, StaticType v) {
  if(c.containsKey(v)) return true;
  c[v] = true;
  return false;
}

String _visit(LuaObject obj, Map<StaticType, bool> visited) {
  obj = obj.deref();

  // Get the object's static type information and keyword.
  final StaticType type = obj.staticTypeInfo;
  // print('visiting: $type');

  // Skip types lua already knows
  const known = [
    StaticType.table,
    StaticType.nil,
  ];

  if(known.contains(type)) return '---@alias ${obj.id} ${_catType(type)}';

  return switch(type.keyword) {
    'class' || 'namespace' => _class(type, visited, obj),
    'enum' => _enum(type, visited, obj),
    final String _ => _type(type, visited, obj),
  };
}

String _class(StaticType type, Map<StaticType, bool> visited, LuaObject obj) {
  if(cached(visited, type)) return '';

  String code = '---@class ${type.id}';
  final fields = switch(obj.isTable) {
    true => obj.fields?.entries.toList(growable: false),
    false => null,
  } ?? [];

  final List<LuaObject> toFuncs = [];
  final List<LuaObject> toVisit = [];
  for(var f in fields) {
    if(f.value?.isNotFunc ?? false) {
      if(f.value != null) {
        toVisit.add(f.value!);
      }
      code += '\n---@field ${f.key} ${_catType(f.value?.staticTypeInfo)}';
    } else {
      toFuncs.add(f.value!);
    }
  }

  code += '\nlocal ${obj.id} = {}\n';

  final String methods = toFuncs.map((e) => _method(obj.id, e)).join('\n');
  final String newTypes = toVisit.map((e) => _visit(e, visited))
    .where((e) => e.isNotEmpty)
    .join('\n');

  return '$code${methods.isEmpty? '' : '$methods\n'}${newTypes.isEmpty? '' : newTypes}';
}

String _enum(StaticType type,  Map<StaticType, bool> visited, LuaObject obj) {
  if(cached(visited, type)) return '';

  String code = '---@enum ${type.id}\n';
  final fields = switch(obj.isTable) {
    true => obj.fields?.entries.toList(growable: false),
    false => null,
  } ?? [];

  code += 'local ${obj.id} = {\n';

  final List<LuaObject> toFuncs = [];

  coerce(Object? value) {
    if(value == null) return 'nil';
    if(value is LuaObject) return coerce(value.value);
    if(value is num) return value.toInt();
    return '"${value.toString()}"';
  }

  for(var f in fields) {
    if(f.value?.isNotFunc ?? false) {
      code += '\t${f.key} = ${coerce(f.value)},\n';
    } else {
      toFuncs.add(f.value!);
    }
  }

  code += '}';

  final String methods = toFuncs.map((e) => _method(obj.id, e)).join('\n');

  return '$code${methods.isEmpty? '' : methods}';
}

String _type(StaticType type,  Map<StaticType, bool> visited, LuaObject obj) {
  if(cached(visited, type)) return '';

  return '\n---@type $type';
}

String _method(String parent, LuaObject ls) {
  final funcDef = ls.funcDef!;
  final args = funcDef.args.map((e) => e.lexeme).join(',');
  final ret = funcDef.returnType.fqn;

  final params = funcDef.args.map((e) => '---@param ${e.lexeme} ${_catType(e.staticTypeInfo)}').join('\n');
  return '${params.isEmpty? '' : '\n$params'}\n---@returns $ret\nfunction $parent.${funcDef.id}($args) end';
}

String _catType(StaticType? type) => _catTypeAux(type, 0);

/// Reference: https://luals.github.io/wiki/annotations/#type
/// 
/// LuaCATS doesn't support full ADTs yet. So we lose some information.
/// But we try to convert to the closest type we can.
String _catTypeAux(StaticType? type, int depth) {
  if(type == null) return 'any';

  final meta = type.meta;
  final args = type.args;
  String out;
  if(meta == StaticTypeMeta.tuple) {
    out = '(${args.map((e) => _catTypeAux(e, depth+1)).join(',')})';
  }
  else if(meta == StaticTypeMeta.or) {
    out = args.map((e) => _catTypeAux(e, depth+1)).join(' | ');
  } else if(meta == StaticTypeMeta.and) {
    out = args.map((e) => _catTypeAux(e, depth+1)).join(' & ');
  } else if(meta == StaticTypeMeta.list) {
    // List length is encoded as a static type argument
    // So we must drop it.
    final a = [...args];

    if(a.isNotEmpty) { a.removeLast(); }

    out = a.map((e) => _catTypeAux(e, depth+1)).join();
    if(a.length > 1 || a.first.meta.arity > 1) {
      out = '($out)';
    }

    out = '$out[]';
  } else if(meta == StaticTypeMeta.not) {
    out = args.map((e) => _catTypeAux(e, depth+1)).join();
    if(args.length > 1 || args.first.meta.arity > 1) {
      out = '($out)';
    }
    out = '¬$out';
  } else if(meta == StaticTypeMeta.func) {
    final String funArgs, funRet;
    final a = [...args];
    final r = _catTypeAux(a.removeAt(0), depth+1);

    if(depth == 1) {
      funArgs = a.map((e) => '${e.id}: ${_catTypeAux(e, depth+1)}').join(',');
      funRet = ' $r';
    } else {
      funArgs = a.map((e) => _catTypeAux(e, depth+1)).join(',');
      funRet = '';
    }

    out = 'fun($funArgs)$funRet';
  } else if(meta == StaticTypeMeta.varargs) {
    if(type.args.length > 1) {
      // Same type as tuple
      out = '(${args.map((e) => _catTypeAux(e, depth+1)).join(',')})';
    } else {
      // Should be the same but without parens.
      out = _catTypeAux(type.args.first, depth+1);
    }
  }
  else {
    out = type.id;
  }

  return out;
}