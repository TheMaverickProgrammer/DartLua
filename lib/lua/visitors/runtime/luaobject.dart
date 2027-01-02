import 'package:puredartlua/lua/passes/lexer.dart';
import 'package:puredartlua/lua/visitors/runtime/scope.dart';
import 'package:puredartlua/lua/visitors/visitor.dart';

/// Shorthand notation for a [Map] of [Object] -> [LuaObject]
/// key-pairs. Note that the [LuaObject] can be null as lua
/// represents these as [LuaType.nil].
typedef LuaFieldsMap = Map<Object, LuaObject?>;

/// Strong type enumerations for all possible internal lua primitives.
/// [LuaType.unresolved] is used for strong type deduction.
/// [LuaType.ref] is used to help identify control flow.
/// All of the others are the expected user-facing lua types.
enum LuaType { unresolved, nil, table, ref, func, value, thread }

/// Used for rich type documentation for the autodoc.
/// Serves no runtime purpose at this time.
/// See: [StaticType.meta].
enum StaticTypeMeta {
  none,
  list,
  tuple,
  func,
  or,
  and,
  not,
  varargs;

  // TODO: Turn meta into a class so we can specify list arity.
  int get arity => switch(this) {
    or || and => 2,
    _ => 1,
  };
}

/// Strict types for static analyzers and autodoc.
/// For example, a [luaObject.value] may be a [LuaType.value]
/// but we can know the declared type should be [StaticType.fqn]
/// and flag it as such during static analysis.
///
/// Paramters and return values can be specified in [FuncExpr]
/// and will appear in the autodoc output.
///
/// The [id] of the type can contain special symbols, for example
/// it's commong for lua types to be defined in different namespaces
/// e.g. `graphics.Rectangle`. For meta-typee information [args]
/// is provided. The Fully Qualified Name [fqn] will be represented
/// like so: `id<T, U, V>` where `T`, `U`, and `V` are types.
/// This can fully represent a union, map, or other generics.
final class StaticType {
  final String id;
  final List<StaticType> args;
  final List<StaticType> xtends;
  final StaticTypeMeta meta;
  final String keyword;

  const StaticType(
    this.id,
    [
      this.args = const [],
      this.xtends = const [],
      this.meta = StaticTypeMeta.none,
      this.keyword = 'type'
    ]
  );

  @override
  bool operator ==(Object other) {
    if(other is! StaticType || other.id != id) return false;
    if(other.meta != meta) return false;
    if(other.keyword != keyword) return false;

    final int len = args.length;
    if(other.args.length != len) return false;

    for(int i = 0; i < len; i++) {
      if(other.args[i] != args[i]) return false;
    }

    return true;
  }

  @override
  int get hashCode => Object.hash(id, meta, keyword, Object.hashAll(args));

  @override
  String toString() {
    if(args.isEmpty) {
      return id;
    }

    return switch(meta) {
      StaticTypeMeta.none => '$id<${args.join(', ')}>',
      _ => id,
    };
  }

  String get fqn => toString();

  bool get isSubtype => xtends.isNotEmpty;
  bool get isNotSubtype => !isSubtype;

  static const StaticType thread = StaticType('thread');
  static const StaticType table = StaticType('table');
  static const StaticType any = StaticType('any');
  static const StaticType nil = StaticType('nil');
  static const StaticType string = StaticType('string');
  static const StaticType integer = StaticType('int');
  static const StaticType double = StaticType('double');
  static const StaticType number = StaticType('number');
  static const StaticType boolean = StaticType('bool');

  const StaticType.enums(String name): this(name, const [], const [], StaticTypeMeta.none, 'enum');
  const StaticType.klass(String name, {List<StaticType> xtends = const []}): this(name, const [], xtends, StaticTypeMeta.none, 'class');
  const StaticType.namespace(String name): this(name, const [], const [], StaticTypeMeta.none, 'namespace');

  StaticType.toClass(StaticType from, [List<StaticType> xtends = const []]): this(from.id, from.args, xtends, from.meta, 'class');
  StaticType.toStruct(StaticType from): this(from.id, from.args, [], from.meta, 'struct');
  StaticType.toData(StaticType from): this(from.id, from.args, [], from.meta, 'data');
  StaticType.toNamespace(StaticType from): this(from.id, from.args, [], from.meta, 'namespace');

  /// The return type [ret] is encoded as the first element of the [args] list.
  StaticType.function(
    String name,
    [List<StaticType> args = const [], StaticType ret = StaticType.any]):
    this(name, [ret, ...args], [], StaticTypeMeta.func
  );
  StaticType.varargs([StaticType? t]): this('...${t ?? ''}', [?t], [], StaticTypeMeta.varargs);
  /// Note: List encodes its size as an extra type.
  StaticType.list(StaticType t, [int? sz]): this('[${sz ?? ''}]$t', [t, StaticType(sz?.toString() ?? '')], [], StaticTypeMeta.list);
  StaticType.and(StaticType a, StaticType b): this('$a & $b', [a, b], [], StaticTypeMeta.and);
  StaticType.or(StaticType a, StaticType b): this('$a | $b', [a, b], [], StaticTypeMeta.or);
  StaticType.not(StaticType a): this('¬$a', [a], [], StaticTypeMeta.not);
  StaticType.tuple(List<StaticType> ts) : this('(${ts.join(', ')})', ts, [], StaticTypeMeta.tuple);

  /// Visit static types and transform them to renderable html.
  String html(StaticTypeTips? tips) {
    final String tip = switch(tips?[this]) {
      null => '',
      final String s => ' data-tooltip="$s"',
    };
    String out;
    if(meta == StaticTypeMeta.tuple) {
      out = args.map((e) => e.html(tips)).join(', ');
      out = '($out)';
    } else if(meta == StaticTypeMeta.or) {
      out = args.map((e) => e.html(tips)).join(' | ');
    } else if(meta == StaticTypeMeta.and) {
      out = args.map((e) => e.html(tips)).join(' & ');
    } else if(meta == StaticTypeMeta.list) {
      // List length is encoded as a static type argument
      // So we must drop it.
      final a = [...args];

      final String arity;
      if(a.isNotEmpty) { arity = a.removeLast().toString(); }
      else { arity = ''; }

      out = a.map((e) => e.html(tips)).join();
      if(a.length > 1 || a.first.meta.arity > 1) {
        out = '($out)';
      }

      out = '[$arity]$out';
    } else if(meta == StaticTypeMeta.not) {
      out = args.map((e) => e.html(tips)).join();
      if(args.length > 1 || args.first.meta.arity > 1) {
        out = '($out)';
      }
      out = '¬$out';
    } else {
      out = toString();
    }

    return '<span class="arg"$tip>$out</span>';
  }
}

/// Map StaticTypes to additional tool tip information
/// in the autodoc output html.
typedef StaticTypeTips = Map<StaticType, String>;

/// Coroutine status values.
enum LuaThreadStatus { suspended, running, dead }

/// A type to represent if the callstack was unwound b/c of
/// the lua `return` keyword. Stores the [value] of the operation
/// to unpack. See [ReturnStmtCallStackUnwind] and
/// [ReturnStmtDoNotUnwind].
///
/// Not treated as an actual exception or error.
class LuaReturnValueException {
  final List<LuaObject> argpack;

  LuaReturnValueException(this.argpack);
}

/// A type to represent if the callstack was unwound b/c of
/// the lua `break` keyword. A `break` statement can only
/// be inside a loop construct like `for`, `while`, and `repeat`.
/// The parser must report a `break` statement outside of a loop
/// so the runtime can bubble up out of the construct safely while
/// visiting all loop nodes.
///
/// Not treated as an actual exception or error.
class LuaBreakStmtException {}

/// This class provides an API for effortlessly constructing
/// lua function objects.
///
/// Use [LuaFuncBuilder.create] and then chain calls with [arg] to
/// introduce terms to the final function definition. Use [self] if
/// the function should support 'self' as a parameter in-place.
/// Use [exec] to provide a closure definition. This also acts
/// as the terminator to build the [FuncExpr] node and returns
/// the [LuaObject] result.
class LuaFuncBuilder {
  final String id;
  final List<DeclArg> args = [];
  StaticType returnType = StaticType.any;

  LuaFuncBuilder._(this.id);

  factory LuaFuncBuilder.create(String id) => LuaFuncBuilder._(id);

  /// Create a [DeclArg] node corresponding to the [id].
  LuaFuncBuilder arg(String id, [StaticType? type]) =>
      this..args.add(
        DeclArg(
          Token.synthesized(id),
          isOptional: false,
          staticTypeInfo: type,
        ));

  /// Create an optional [DeclArg] node corresponding to the [id].
  /// The generated HTML documentation will decorate this parameter
  /// with '[]' pairs. This named argument does nothing to the
  /// semantics or the lua runtime.
  LuaFuncBuilder option(String id, [StaticType? type]) =>
      this..args.add(
        DeclArg(
          Token.synthesized(id),
          isOptional: true,
          staticTypeInfo: type,
        ));

  LuaFuncBuilder self([StaticType? type]) =>
      this
        ..args.add(
            DeclArg(
              Token.synthesized('self', type: TokenType.kSelf),
              staticTypeInfo: type
            )
          );

  LuaFuncBuilder varargs([StaticType? type]) =>
      this
        ..args.add(
            DeclArg(
              Token.synthesized('...', type: TokenType.kSpread),
              isOptional: false,
              staticTypeInfo: StaticType.varargs(type),
              )
            );

  LuaFuncBuilder returns(StaticType type) => this..returnType = type;

  LuaObject exec({Function? call}) {
    final closure = call ?? () => LuaObject.variable('ret_$id', null);

    final token = Token.synthesized(id);
    final def = FuncExpr.named(
      token,
      body: [],
      args: args,
      idParts: [RawExpr(token)],
      returnType: returnType,
    );

    return LuaObject.func(id, def, closure);
  }
}

/// The configuration class for [LuaObject.doc] instances.
/// To add documentation use the [LuaDoc] constructor.
/// Provide a [category] and the generated docs will group it with
/// those objects sharing the same category.
/// To omit the [LuaObject] from the generated docs, use [LuaDoc.skip].
///
/// ### WARNING
/// LuaDoc objects do not pass through other LuaObjects.
/// If the original LuaObject this was attached to has been cloned or copied,
/// the LuaDoc information will be dropped from those clones or copies.
class LuaDoc {
  /// Which category the associated [LuaObject] belongs.
  String? category;

  /// See [html].
  String? _html;

  /// A helper function that maps a table's primitive fields
  /// to their html documentation. This is useful if your
  /// lua object contains fields that are not [LuaObject]s
  /// such as [int] or [bool].
  /// The auto doc will print them as-is without further inspection.
  /// Using this helper will produce additional documentation.
  final String Function(Object value)? keyValueHtml;

  /// A helper function that filters what values or enums
  /// from your table will be present in the generated docs.
  /// This is useful if you must have symbols in your runtime
  /// but wish to exclude those from public documentations.
  final bool Function(Object value)? exclude;

  /// Whether or not the [LuaObject] associated should be
  /// rendered out to html.
  final bool noHtml;

  /// Sets private [_html] to [str].
  set html(String str) => _html = str;

  /// The getter for [_html] which returns empty string if null.
  String get html => _html ?? '';

  /// The positive variant of [noHtml].
  bool get includeHtml => !noHtml;

  /// Configuration sets [noHtml].
  LuaDoc.skip() : noHtml = true, keyValueHtml = null, exclude = null;

  /// Custom configuration associated with some [LuaObject].
  LuaDoc({this.category, String? html, this.keyValueHtml, this.exclude})
    : noHtml = false,
      _html = html;
}

class LuaObject {
  /// The variable name.
  /// Note that if this instance is a value in a table,
  /// then the table may know it by a different name. See [fields].
  final String id;

  /// If non-null, this is an attribute given to this variable.
  final String? attr;

  /// If this object has html content, it may
  /// show up in the autodoc generation.
  LuaDoc? doc;

  /// For non-table lua objects, this stores the value.
  Object? _value;

  /// For table lua objects, this stores all keys and values.
  LuaFieldsMap? _fields;

  /// Lua objects can have meta tables which is a pointer
  /// to another [LuaObject] table.
  LuaObject? _metatable;

  /// If this lua object is a function, it will have [FuncExpr]
  /// node with information about its arguments.
  FuncExpr? funcDef;

  /// If this lua object is a function, it will have [Scope]
  /// to evaluate closures correctly.
  Scope? scope;

  /// Whenever this lua object is accessed to read its [value]
  /// or [fields], then a callback can be provided with the name
  /// of the field which was accessed.
  Function(Object)? _onRead;

  /// Whenever this lua object has its [value]
  /// or [fields] changed (written), then a callback can be provided
  /// with the name of the field which was written.
  Function(Object, Object?)? _onWrite;

  /// How often this object was read or written during evaluation.
  /// Can be used for optimization and reporting unused variables.
  int uses = 0;

  /// A programmer may assign this lua object an expected type
  /// which the semantic pass must test. If no type is provided
  /// via [setStaticType] then it's [StaticType.any] which is the default
  /// Lua behavior.
  StaticType? _expectedType;

  /// A reference object to a [LuaObjectNoSemantics] type
  /// should be treated transitively as a [LuaObjectNoSemantics] type.
  bool get skipSemanitcs =>
      this is LuaObjectNoSemantics ||
      switch (isRef) {
        true => deref().skipSemanitcs,
        false => false,
      };

  /// A lua object is nil if both its [value] and [fields]
  /// are nil.
  ///
  /// A reference to a nil lua object is treaded
  /// transitively as a nil lua object.
  bool get isNil => switch (isRef) {
    true => deref().isNil,
    false => _value == null && _fields == null,
  };

  /// Query the negation of [isNil].
  bool get isNotNil => !isNil;

  /// A lua object is a table if its fields are non null.
  ///
  /// A reference to a nil lua object is treaded
  /// transitively as a nil lua object.
  bool get isTable => switch (isRef) {
    true => deref().isTable,
    false => _fields != null,
  };

  /// Query the negation of [isTable].
  bool get isNotTable => !isTable;

  /// Query if the stored [value] is of type [LuaObject].
  bool get isRef => _value is LuaObject;

  /// Query if the stored [value] is not a reference and the value is not null.
  bool get isValue => !isRef && _value != null;

  /// Query if this lua object has a [Function] stord in [value].
  /// For the metamethod `__call` see [isCallable].
  bool get isFunc => switch (isRef) {
    true => deref().isFunc,
    false => _value is Function,
  };

  /// Query the negation of [isFunc].
  bool get isNotFunc => !isFunc;

  /// Query if this object's meta table has __call defined.
  bool get isCallable => _metatable?.hasField('__call') != null;

  /// Query if this object does not have __call defined in the meta table.
  bool get isNotCallable => !isCallable;

  /// Query if the stored [value] is of type [LuaThread].
  bool get isThread => switch (isRef) {
    true => deref().isThread,
    false => _value is LuaThread,
  };

  /// Query the negation of [isThread].
  bool get isNotThread => !isThread;

  /// Query if std "print" can print the [value].
  /// This is short for asking if the lua object is a table
  /// or a function, which would return the address in the VM
  /// at runtime for this lua obejct.
  bool get isPrintable => switch (isRef) {
    true => deref().isPrintable,
    false => !isTable && !isFunc,
  };

  /// In lua, all values have a truthyness which
  /// means they can be used in conditional statements.
  /// If [value] is null or false, then the result is false.
  /// All other values and the result is true.
  /// If this lua object is a table, then the result is true.
  bool get isTruthy => switch (isRef) {
    true => deref().isTruthy,
    false => switch (isTable) {
      false => switch (_value) {
        null || false => false,
        _ => true,
      },
      true => true,
    },
  };

  /// Query the negation of [isTruthy].
  bool get isFalsey => !isTruthy;

  /// Convenience util to project this lua object
  /// into a map entry keyed by its own [id].
  MapEntry<String, LuaObject> get asMapEntry =>
      MapEntry<String, LuaObject>(id, this);

  /// Query the internal [LuaType] based on if the following
  /// properties hold. Note that these are internal types
  /// and not directly from the lua spec.
  /// - [isNil]
  /// - [isRef]
  /// - [isFunc]
  /// - [isThread]
  /// - [isTable]
  /// - [isValue]
  ///
  /// Otherwise the result is [LuaType.unresolved].
  LuaType get type {
    if (isNil) return LuaType.nil;
    if (isRef) return LuaType.ref;
    if (isFunc) return LuaType.func;
    if (isThread) return LuaType.thread;
    if (isTable) return LuaType.table;
    if (isValue) return LuaType.value;
    return LuaType.unresolved;
  }

  /// Returns the lua runtime type information.
  /// Unlike vanilla lua, this runtime comes with
  /// additional runtime semantics.
  ///
  /// **CAUTION**
  /// Note that this is not a substitution for the
  /// std function "typeof". This is for coders
  /// debugging the runtime if needed!
  String get typeinfo {
    final String meta = switch (skipSemanitcs) {
      true => '<noSemantics> ',
      false => '',
    };

    final out = switch (type) {
      LuaType.unresolved => '<unresolved>',
      LuaType.value => '${value.runtimeType}',
      LuaType.ref => 'ref ${deref().typeinfo}',
      LuaType.nil => 'nil',
      LuaType.table => 'table',
      LuaType.func => 'func',
      LuaType.thread => 'thread',
    };

    return '$meta$out';
  }

  /// Returns the lua equivalent runtime type
  /// information. The result is the same as
  /// what lua `type(x)` would return. This
  /// is useful for quick type checking and
  /// printing helpful error messages.
  String get luaTypeInfo {
    if (isTable) return 'table';
    if (isFunc) return 'function';
    if (isThread) return 'thread';
    return switch (deref().value) {
      null => 'nil',
      final int _ => 'num',
      final double _ => 'num',
      final bool _ => 'boolean',
      final String _ => 'string',
      final Object _ => 'userdata',
    };
  }

  LuaObject setDoc({
    String? category,
    String? html,
    String Function(Object value)? keyValueHtml,
    bool Function(Object value)? exclude,
  }) {
    doc = LuaDoc(
      category: category,
      html: html,
      keyValueHtml: keyValueHtml,
      exclude: exclude,
    );
    return this;
  }

  /// Assign to this object static type information.
  /// This information will be used in semantic passes, if included.
  LuaObject setStaticType(StaticType t) {
    _expectedType = t;
    return this;
  }

  /// Returns the static type information assigned to this object.
  StaticType get staticTypeInfo =>
    deref()._expectedType ?? (isTable? StaticType.table : StaticType.any);

  /// Returns the arity of this object.
  /// For lua table length, see [tableSize];
  int get arity {
    uses++;

    return switch (type) {
      LuaType.ref => deref().arity,
      LuaType.nil || LuaType.unresolved || LuaType.func => 0,
      LuaType.table => _fields?.length ?? 0,
      LuaType.value => 1,
      LuaType.thread => 0,
    };
  }

  /// Begins at field "1" and increments this key by one
  /// until no field is found with that key. Returns the
  /// largest integer field found minus one.
  /// This mimics lua's table len (#) behavior.
  int get tableSize {
    uses++;
    _onRead?.call('self');

    int i = 1;
    while (hasField(i)) {
      i++;
    }

    return i - 1;
  }

  /// Convenience method to implement std table
  /// methods.
  ///
  /// Returns null if there is a problem
  /// Otherwise returns a lua object.
  LuaObject? tableInsert(int index, LuaObject value) {
    uses++;
    if (isTable) {
      final int sz = tableSize;
      if (index < 1 || index > tableSize + 1) return null;

      final List<Object> vals = [];

      int others = index;
      while (hasField(others)) {
        vals.add(readField(others)!);
        others++;
      }

      writeField(index, value);

      if (others <= sz) {
        while (others > 0) {
          writeField(others + 1, vals.removeLast());
          others--;
        }
      }

      return LuaObject.nil('field');
    }

    return null;
  }

  /// Convenience method to implement std table
  /// methods.
  ///
  /// Returns null if there was a problem.
  /// Otherwise, returns the removed lua object.
  LuaObject? tableRemove(int index) {
    uses++;
    if (isTable) {
      LuaObject? out;
      deref()._fields?.removeWhere((key, value) {
        if (key == index.toString()) {
          out = value;
          return true;
        }

        return false;
      });
      return out;
    }

    return null;
  }

  /// Bumps [uses] by one and
  /// returns the stored [_fields]
  /// if a table or [_value] otherwise.
  Object? get value {
    uses++;
    _onRead?.call('self');

    return switch (isTable) {
      true => deref()._fields,
      false => switch (_value) {
        final LuaObject obj => obj.deref().value,
        _ => _value,
      },
    };
  }

  /// Inspects [this.value]. If the type
  /// is [LuaObject], inspects its [this.value].
  /// If the underlying value type is [T], then
  /// it is returned. If no underlying value type
  /// matches [T], the [null] is returned.
  ///
  /// For tables, see [fieldValueAs].
  T? valueAs<T>() {
    uses++;
    _onRead?.call('self');

    return switch (value) {
      final LuaObject obj => switch (obj.value) {
        final T v => v,
        _ => null,
      },
      final T v => v,
      _ => null,
    };
  }

  /// If [value] is [int], then returns [int].
  /// Otherwise, is null.
  ///
  /// If you want any numerical type supported by Dart,
  /// use `valueAs<num>()`.
  int? valueAsInt() {
    final num? n = valueAs<num>();
    if (n == null) return null;

    final int i = (n ~/ 1);

    if (i.toDouble() == n.toDouble()) {
      return i;
    }

    return null;
  }

  /// Returns the stored [_fields] value
  LuaFieldsMap? get fields => deref()._fields;

  /// This machinery assigns the value [from]
  /// to this lua object.
  /// Bumps [uses] by one and stores
  /// [from] as the new [_value] or [_fields]
  /// depending on the type of [from].
  set value(Object? from) {
    uses++;
    funcDef = null;
    scope = null;
    _expectedType = null;
    if (from == null) {
      _value = null;
      _fields = null;
    } else if (from is LuaFieldsMap) {
      _value = null;
      _fields = from;
      _expectedType = StaticType.table;
    } else if (from is LuaObject) {
      _value = from.deref();
      _fields = null;
      _expectedType = from._expectedType;

      if (from.isFunc) {
        // Functions carry function definition information.
        // Copy this too.
        funcDef = from.funcDef;
        scope = from.scope;
      }
    } else {
      _value = from;
      _fields = null;
    }
    _onWrite?.call('self', from);
  }

  /// Creates and returns a [LuaObject.ref] instance
  /// of itself.
  LuaObject toRef() => LuaObject.ref(this);

  /// Attempts to execute the [value] closure if [isFunction] is true.
  /// Otherwise this throws an error.
  Object? call() {
    uses++;
    return switch (skipSemanitcs) {
      true => () {
        return LuaObject.noSemantics('call_ret');
      },
      false => switch (value) {
        final Function func => func(),
        _ => throw 'Not a function "$id".',
      },
    };
  }

  /// Internal utility method to determine if this
  /// unpacked lua object is a table and has a field with value [key].
  bool hasField(Object key) {
    final ptr = deref();
    if (ptr.isTable) {
      return ptr._fields?.containsKey(_keyFrom(key)) ?? false;
    }
    return false;
  }

  /// If this lua object is a table,
  /// then reads [_fields] by [key] and returns the value.
  /// Otherwise null is returned.
  Object? readField(Object key) {
    uses++;
    final k = _keyFrom(key);
    _onRead?.call(k);

    if (skipSemanitcs) return LuaObjectNoSemantics(k.toString());

    if (isRef) {
      return deref().readField(k);
    } else if (isTable) {
      return switch (_fields?[k]) {
        final LuaObject obj => obj.deref(),
        null => null,
      };
    } else {
      // Not allowed except on tables.
      return null;
    }
  }

  /// If this lua object has a meta table
  /// then reads [_metatable] by string [key]
  /// and returns the value.
  ///
  /// Otherwise null is returned.
  Object? readMetatable(String key) {
    uses++;
    _onRead?.call(key);

    if (skipSemanitcs) return LuaObjectNoSemantics(key);

    return deref()._metatable?.readField(key);
  }

  /// Sets [_metatable] to [mt] overwriting any previous table.
  void setMetatable(LuaObject mt) {
    deref()._metatable = mt;
  }

  /// Returns the [_metatable] or [LuaObject.nil].
  LuaObject getMetatable() =>
      deref()._metatable ?? LuaObject.nil('$id.metatable');

  /// Inspects the result of [readField] with [key].
  /// If the result's type is [LuaObject], then
  /// it also inspects its [this.value].
  /// If the underlying value type is [T], then
  /// it is returned. If no underlying value type
  /// matches [T], then [or] is returned.
  ///
  /// For non-table lua objects, see [valueAs].
  ///
  /// ### Implicit Casting
  /// If the underlying value is of type
  /// [double] and the requested [T] type is [int]
  /// then an implicit cast is performed.
  ///
  /// This is because in lua, reals and integers
  /// are stored the same way and the fractional
  /// part of the stored value determines whether
  /// or not some lua value is or isn't an integer.
  T? fieldValueAs<T>(Object key, {T? or}) {
    uses++;
    if (skipSemanitcs) return or;

    final v = switch (readField(key)) {
      final LuaObject obj => obj.value,
      final Object? other => other,
    };

    if (v is double && T == int) {
      return v.toInt() as T;
    }

    return switch (v) {
      final T obj => obj,
      _ => or,
    };
  }

  /// If this lua object is a table, then
  /// it writes [value] to [key] and returns the field [key].
  /// Otherwise if the lua object is not a table, then null is returned.
  ///
  /// Alternatively, if the field [value] is known to be a [LuaObject]
  /// whose [LuaObject.id] will be the same as [key], then consider
  /// using [writeFieldFrom].
  Object? writeField(Object key, Object? value) {
    if (skipSemanitcs) return LuaObject.noSemantics(key.toString());

    if (isNil) {
      throw 'Tried to add field "$key" on nil "$id".';
    }

    final k = _keyFrom(key);

    Object? result;
    if (isRef) {
      result = deref().writeField(k, value);
    } else if (isTable) {
      result = switch (_fields![k]) {
        final LuaObject obj => obj.value = value,
        null => _fields![k] = LuaObject.variable(k.toString(), value),
      };
    }
    _onWrite?.call(k, value);
    return result;
  }

  /// Given a [LuaObject], adopt it as a field with the name
  /// given by [LuaObject.id].
  void writeFieldFrom(LuaObject value) {
      writeField(value.id, value);
  }

  /// A convenience utility to write all fields from some input [map].
  /// This assumes you may need the name of the field to be different
  /// from any existing [LuaObject.id] in the entries.
  ///
  /// Alternatively, if the name of the fields are known to match the
  /// input [LuaObject]s, then consider using [writeFieldsFrom].
  void writeFields(LuaFieldsMap map) {
    final ref = deref();
    for (final f in map.entries) {
      ref.writeField(f.key, f.value);
    }
  }

  /// Given a list of [LuaObject], adopt them as fields with
  /// their name given by [LuaObject.id].
  void writeFieldsFrom(List<LuaObject> luaObjects) {
    final ref = deref();
    for (final o in luaObjects) {
      ref.writeField(o.id, o);
    }
  }

  /// Unpacks a lua object if it holds a reference to another
  /// lua object during runtime. Otherwise if [isRef] is false,
  /// then it returns itself.
  LuaObject deref() {
    if (!isRef) return this;
    return (_value as LuaObject).deref();
  }

  /// Default constructor for some lua object. The variable name
  /// in scope will become [id] and can have either [fields] or
  /// [value] but not both. Adopts the attribute [attr].
  LuaObject(this.id, {LuaFieldsMap? fields, Object? value, this.attr})
    : _value = value,
      _fields = fields,
      assert(
        (value == null || fields == null),
        '''A lua object's storage can either be a value or 
          a set of fields if it should become a table, but it
          cannot have both!
        ''',
      );

  /// Constructs a lua object with [id] for its variable name
  /// in scope with some initial [value]. Adopts the attribute [attr].
  LuaObject.variable(this.id, Object? value, [this.attr]) : super() {
    if (value is LuaFieldsMap) {
      _fields = value;
    } else if (value is LuaObject) {
      this.value = value.deref();
    } else {
      this.value = value;
    }
  }

  /// Constructs a lua object with [id] for its variable name
  /// in scope with some set of [fields]. These [fields] are
  /// dart [Object] values which means they can be primitives.
  /// Adopts the attribute [attr].
  ///
  /// If [fields] is null, [_fields] will be assigned to the
  /// empty map `{}`.
  ///
  /// Alternatively, if the fields of the table are ALL [LuaObject]s,
  /// whose names will be exactly the same as the field key, then
  /// [LuaObject.tableFrom] can be used instead.
  LuaObject.table(this.id, [Map<Object, Object?>? fields, this.attr]) 
  : super() {
    _expectedType = StaticType.table;
    _fields =
        fields?.map((k, v) => MapEntry(k, v?.toLua(k.toString()) ?? LuaObject.nil(k.toString()))) ??
        {};
  }

  /// A convenience factory constructor when the fields-to-be
  /// share the same exact name as the key in the output table.
  /// Calls [LuaObject.table] with the keys provided by [LuaObject.id].
  ///
  /// If raw values (dart [Object]s) are needed, then use [LuaObject.table]
  /// and map the keys to their values.
  factory LuaObject.tableFrom(String id, List<LuaObject> toFields, {String? attr}) =>
      LuaObject.table(id, {for (final o in toFields) o.id: o}, attr);

  /// Constructs a lua function with [id] for its function name
  /// in scope with some [closure] to be written to [value].
  /// A required [def] is needed to determine the input
  /// arguments and other runtime information.
  ///
  /// Attributes [attr] are omitted from function objects.
  /// A constant variable will point to this object.
  LuaObject.func(this.id, FuncExpr def, Function closure, [Scope? pscope])
    : attr = null,
     super() {
    _fields = {};

    // Order here matters. value will clear funcDef and scope.
    value = closure;
    funcDef = def;
    scope = pscope;
  }

  /// Constructs a lua object with null values and fields.
  /// Adopts attributes [attr].
  LuaObject.nil(this.id, {this.attr});

  /// See [toRef].
  /// > Does NOT adopt the [src] object's attributes and sets it to null.
  LuaObject.ref(LuaObject src) : id = src.id, attr = null, super() {
    _fields = null;
    funcDef = null;
    scope = null;
    _value = src;
  }

  /// Constructs a [LuaObjectNoSemantics] instance whose variable name
  /// in scope is [id].
  factory LuaObject.noSemantics(String id) => LuaObjectNoSemantics(id);

  /// Whenever a lua object's fields or value is read, executes [callback].
  void onRead(Function(Object)? callback) => _onRead = callback;

  /// Whenever a lua object's fields or value is modified (written),
  /// executes [callback]. If the lua object's storage is [value], then
  /// the first argument of [callback] will be 'self'. Otherwise it is
  /// the string name of the field's key.
  void onWrite(Function(Object, Object?)? callback) => _onWrite = callback;

  /// Due to a dart bug, I cannot throw if we're converting a table
  /// or some other unknown data type to a string.
  /// Instead, unhandled types return their variable name wrapped
  /// in angle brackets <>. I'll perform strict type checks as-needed
  /// for known types.
  @override
  String toString() {
    // A thread is also a valid value, but we wish to print
    // the type info in this case.
    if (isThread) {
      return 'thread';
    } else if (isFunc) {
      return 'function';
    } else if (isTable) {
      return 'table';
    } else if (isValue) {
      return switch (value) {
        // Lua promotes decimal values without fractional parts to int.
        final double d => switch ((d - d.toInt()) == 0.0) {
          true => d.toInt(),
          false => d,
        }.toString(),
        _ => value.toString(),
      };
    } else if (isRef) {
      return deref().toString();
    } else if (isNil) {
      return 'nil';
    }

    return '<$id>';
  }
}

/// A type that represents a lua thread.
/// It only stores the address [addr] used by the evaluator.
/// This type is used to distinguish a [LuaObject.value]
/// from other types.
class LuaThread {
  int addr = 0x00;
  LuaThread(this.addr);
}

/// This type is used for multi variable value assignment
/// and for multiple return values.
typedef LuaArgPack = List<LuaObject>;

extension LuaArgPackUnpack on LuaArgPack {
  /// Lua multiargs returned by functions whose length
  /// is of size 1 can be unpacked into a single lua object.
  LuaObject? unpack() {
    if (isNotEmpty) {
      return first;
    }
    return LuaObject.nil('<argpack>');
  }
}

/// Represents a lua object for analyzing irregardless
/// if it is a well-defined variable or value.
/// This permits any visitor to look pass semantic errors
/// and continue marching through the grapheme.
class LuaObjectNoSemantics extends LuaObject {
  LuaObjectNoSemantics(super.id) : super();
}

/// A convenience utility on [Object] to construct
/// [LuaObject] instances in-place.
///
/// See [Object.toLua].
///
/// Additionally has shorthand functions for common
/// internal mechanisms such as [LuaArgPack] unpacking.
extension Native2Lua on Object {
  /// A new [LuaObject.variable] instance
  /// is returned whose variable name in scope is [id].
  LuaObject toLua(String id) => switch (this) {
    final LuaFieldsMap m => LuaObject.table(id, m),
    _ => LuaObject.variable(id, this),
  };

  /// Calls [toLua] with the id of its own
  /// string value.
  /// The helps track values as they're moved around.
  LuaObject toLuaRet() => toLua(toString());

  /// Attempts to return the underlying [LuaObject]
  /// of [this] to be used as a direct handle or
  /// reference. Otherwise null is returned.
  LuaObject? makeLuaRef() => switch (this) {
    final LuaObject obj => obj,
    _ => null,
  };

  /// Tries to unpack a list of values into a single value.
  /// If [this] is [LuaObject] returns itself.
  /// If [this] is [LuaArgPack] use the method.
  /// If [this] is anything else, convert to a lua object.
  LuaObject? unpack() => switch (this) {
    final LuaObject obj => obj,
    final LuaArgPack p => p.unpack(),
    final Object o => o.toLua('arg'),
  };
}

/// Utility to help get the best value in [key] to use
/// directly as a [LuaObject.field] key.
Object _keyFrom(Object key) => switch(key) {
      final LuaObject lo => lo.isTable? lo : lo.value,
      final Object o => o
    } ?? LuaObject.nil(key.toString());

extension ListToLuaEnum<T> on List<T> {
  /// One can use this on a list of enum values
  /// or any other type and immediately construct a lua object
  /// which behaves like an enum namespaced by [id].
  ///
  /// Map each index in the list to the runtime value with [indexToValue].
  /// Map each dart value in the list to a lua field [valueToName].
  /// The new object, including its values, is assigned [type]. If none is provided,
  /// the default is [StaticType.any].
  LuaObject toLuaEnum(String id,
  {
    required Object Function(int) indexToValue,
    required String Function(T) valueToName,
    StaticType? type
  }) => LuaObject.table(id, {
      for (int i = 0; i < length; i++)
        valueToName(this[i]): LuaObject.variable(valueToName(this[i]), indexToValue(i))
              ..setStaticType(type ?? StaticType.any)
      }
  ).setStaticType(type ?? StaticType.any);
}