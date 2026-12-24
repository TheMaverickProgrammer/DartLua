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

  return index
    .map((e) => _visit(e.value, visited))
    .where((e) => e.isNotEmpty)
    .join('\n');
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

  if(known.contains(type)) return '--@alias ${obj.id} $type';

  return switch(type.keyword) {
    'class' || 'namespace' => _class(type, visited, obj),
    'enum' => _enum(type, visited, obj),
    final String _ => _type(type, visited, obj),
  };
}

String _class(StaticType type, Map<StaticType, bool> visited, LuaObject obj) {
  if(cached(visited, type)) return '';

  String code = '--@class ${type.id}\n';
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
      code += '--@field ${f.key} ${f.value?.staticTypeInfo.fqn ?? ''}\n';
    } else {
      toFuncs.add(f.value!);
    }
  }

  code += 'local ${obj.id} = {}\n';

  final String methods = _funcs(toFuncs);
  final String newTypes = toVisit.map((e) => _visit(e, visited))
    .where((e) => e.isNotEmpty)
    .join('\n');

  return '$code$methods$newTypes';
}

String _enum(StaticType type,  Map<StaticType, bool> visited, LuaObject obj) {
  if(cached(visited, type)) return '';

  String code = '--@enum ${type.id}\n';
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

  code += '}\n';

  final String methods = _funcs(toFuncs);

  return '$code$methods';
}

String _type(StaticType type,  Map<StaticType, bool> visited, LuaObject obj) {
  if(cached(visited, type)) return '';

  return '--@type $type';
}

String _funcs(List<LuaObject> ls) {
  return ''; // TODO
}

