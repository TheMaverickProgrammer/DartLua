import 'dart:math' as math;
import 'package:puredartlua/lua/visitors/runtime/luaobject.dart';
import 'package:puredartlua/lua/visitors/runtime/base.dart';

const String catRuntime = 'Runtime';
const String catModules = 'Modules';

final StaticType typeNonNullAny =
  StaticType.and(
    StaticType.any,
    StaticType.not(StaticType.nil)
  );

final StaticType typeIntOrNil =
  StaticType.or(StaticType.integer, StaticType.nil);

final StaticType typeNumberOrInt =
  StaticType.or(StaticType.number, StaticType.integer);

final StaticType typeKVPair = StaticType.tuple([typeNonNullAny, StaticType.any]);
final StaticType typeKVIPair = StaticType.tuple([StaticType.integer, StaticType.any]);
final StaticType typePCallResults = StaticType.tuple([StaticType.boolean, StaticType.varargs()]);
typedef StdPrintCallback = void Function(String);

/// If one implementation for coroutines are needed, then
/// all implementations for the coroutine API are needed.
/// This class provides a quick configuration for all methods.
class CoroutineCallbacks {
  /// This is called by the closure defined in [initStdCoroutines].
  /// The callback expects a [LuaObject] argument which will have
  /// satisfied [LuaObject.isFunc]. The implementation expected
  /// to return an [int] address value of the designated coroutine.
  int Function(LuaObject fn) onCoroutineCreate;

  /// Given a coroutine [int] address, return the status of the
  /// coroutine as a [String].
  String Function(int addr) onCoroutineStatus;

  /// Given a coroutine [int] address and optional [vargs],
  /// resume that coroutine and return a value. Multiple values will
  /// be unpacked by the runtime.
  LuaArgPack Function(int addr, List<LuaObject> vargs) onCoroutineResume;

  /// Given a list of lua value [args], perform the coroutine
  /// yield behavior.
  LuaArgPack Function(List<LuaObject> args) onCoroutineYield;

  /// Handle the scope pop to collect the stack information
  /// via [BaseRuntime.coCtrlStruct] before it is set to null.
  void Function(CoCtrlStruct) onCoroutinePopScope;

  CoroutineCallbacks({
    required this.onCoroutineCreate,
    required this.onCoroutineResume,
    required this.onCoroutineStatus,
    required this.onCoroutineYield,
    required this.onCoroutinePopScope,
  });
}

/// Implements the lua standard libraries.
/// Some implementations need further defining by the programmer
/// such as [Std.onRequireImpl] called in [initStdRequire].
///
/// The entry point is [Std.initStdRuntime].
mixin Std on BaseRuntime {
  /// This is called by the closure defined in [initStdRequire]
  /// after the call to [Std.onRequireImpl]. In this way,
  /// programmers can configure the implementation details
  /// of `require` on a case-by-case basis (if needed) while
  /// still performing general book keeping for each.
  void Function(String)? onRequireImplComplete;

  /// Support coroutines by setting this field to a
  /// non-null implementation.
  CoroutineCallbacks? coroutineImpls;

  void initStdRuntime() {
    initStdMetatables();
    initStdStrings();
    initStdRequire();
    initStdIPairs();
    initStdPairs();
    initStdNext();
    initStdTable();
    initStdPrint();
    initStdMath();
    initMiscRuntime();
  }

  /// Defines the following global functions:
  /// - setmetatable(t, mt)
  /// - getmetatable(t)
  /// - rawset(t,k,v)
  /// - rawget(t,k)
  /// - rawquals(t,k)
  void initStdMetatables() {
    final defSetMetatable = LuaFuncBuilder.create('setmetatable')
        .arg('t', StaticType.table)
        .arg('mt', StaticType.table)
        .exec(
          call: () {
            final t = findVar('t');
            final mt = findVar('mt');

            if (t == null || t.isNotTable) {
              throw 'Expected lua table as first argument.';
            }

            if (mt == null || mt.isNotTable) {
              throw 'Expected lua table as second argument.';
            }

            t.setMetatable(mt);
          },
        );

    defGlobal(defSetMetatable).doc = LuaDoc(
      category: catRuntime,
      html: '''
      Given lua table <code>t</code> and a table of functions <code>mt</code>,
      sets <code>t</code>'s metatable to <code>mt</code>.
      ''',
    );

    final defGetMetatable = LuaFuncBuilder.create('getmetatable')
        .arg('t', StaticType.table)
        .exec(
          call: () {
            final t = findVar('t');

            if (t == null || t.isNotTable) {
              throw 'Expected lua table as first argument.';
            }

            return t.getMetatable();
          },
        );

    defGlobal(defGetMetatable).doc = LuaDoc(
      category: catRuntime,
      html: '''
      Given lua table <code>t</code>, returns the metatable used
      by <code>t</code> or <code>nil</code> if no metatable is set.
      ''',
    );

    final defRawSet = LuaFuncBuilder.create('rawset')
        .arg('t', StaticType.table)
        .arg('k', typeNonNullAny)
        .arg('v', StaticType.any)
        .exec(
          call: () {
            final t = findVar('t');

            if (t?.isNotTable ?? true) {
              throw 'Expected lua table as first argument.';
            }

            final k = findVar('k');

            if (k?.isNil ?? true) {
              throw 'Expected non-null key for second argument';
            }

            final v = findVar('v');

            t!.writeField(k ?? LuaObject.nil('key'), v);
            return t;
          },
        );

    defGlobal(defRawSet).doc = LuaDoc(
      category: catRuntime,
      html: '''
      Given lua table <code>t</code>, sets the value <code>v</code>
      to the table's <code>k</code> key index. This does not trigger
      <code>__newindex</code>.<br/>Returns <code>t</code>.
      ''',
    );

    final defRawGet = LuaFuncBuilder.create('rawget')
        .arg('t', StaticType.table)
        .arg('k', typeNonNullAny)
        .returns(StaticType.any)
        .exec(
          call: () {
            final t = findVar('t');

            if (t?.isNotTable ?? true) {
              throw 'Expected lua table as first argument.';
            }

            final k = findVar('k');

            if (k?.isNil ?? true) {
              throw 'Expected non-null key for second argument';
            }

            return t!.readField(k!);
          },
        );

    defGlobal(defRawGet).doc = LuaDoc(
      category: catRuntime,
      html: '''
      Given lua table <code>t</code>, returns the value in the table
      by key <code>k</code>. This does not trigger
      <code>__index</code>.
      ''',
    );

    final defRawEquals = LuaFuncBuilder.create('rawequal')
        .arg('a', StaticType.any)
        .arg('b', StaticType.any)
        .returns(StaticType.boolean)
        .exec(
          call: () {
            final a = findVar('a');
            final b = findVar('b');

            Object? lval = a;
            if (a is LuaObject) {
              lval = a.value;
            }

            Object? rval = b;
            if (b is LuaObject) {
              rval = b.value;
            }

            return lval == rval;
          },
        );

    defGlobal(defRawEquals).doc = LuaDoc(
      category: catRuntime,
      html: '''
      Given lua objects or values <code>a</code> and <code>b</code>, returns whether
      they are both equal by comparing references or values if primitives.
      Unlike the equality operator, this method does not invoke metamethod <code>__eq</code> if present.
      ''',
    );
  }

  void initStdStrings() {
    final defToString = LuaFuncBuilder.create('tostring')
        .arg('value', StaticType.any)
        .returns(StaticType.string)
        .exec(
          call: () {
            final value = findVar('value');
            if (value == null) return 'nil';
            return value.toString();
          },
        );

    defGlobal(defToString).doc = LuaDoc(
      category: catRuntime,
      html: '''
      Converts any lua object into a printable string.</br>
      Depending on the runtime implementation, calling
      <code>tostring</code> on tables
      and functions print their address.
      ''',
    );

    // https://www.lua.org/pil/2.html
    final defType = LuaFuncBuilder.create('type')
        .arg('obj', StaticType.any)
        .returns(StaticType.string)
        .exec(
          call: () {
            final obj = findVar('obj');
            switch (obj) {
              case null:
                // Case: internal form.
                return 'nil';
              case final LuaObject lua:
                if (lua.isFunc) return 'function';
                if (lua.isTable) return 'table';
                if (lua.isNil) return 'nil';
                return switch (lua.value) {
                  final String _ => 'string',
                  final num _ => 'number',
                  final bool _ => 'boolean',
                  _ => 'userdata',
                };
            }
          },
        );

    defGlobal(defType).doc = LuaDoc(
      category: catRuntime,
      html: '''
      Returns the name of the lua object's type as a <code>string</code>.<br/>
      The supported types are:
      <ol>
      <li>function</li>
      <li>table</li>
      <li>nil</li>
      <li>string</li>
      <li>number</li>
      <li>boolean</li>
      </ol>
      If the runtime detects a value other than the
      primitives listed above, then <code>"userdata"</code>
      is returned.
      ''',
    );
  }

  void initStdRequire() {
    exec() {
      final path = findVar('path');
      final v = path?.valueAs<String>();
      if (v == null) {
        final type = v.runtimeType;
        throw 'Expected string for "path" in `require(path)`. Was $type.';
      }

      Object? result;
      final prevScope = scope;
      try {
        pushScope();
        result = onRequireImpl?.call(v, this);
      } catch (e) {
        addError(e.toString());
      } finally {
        restoreScope(prevScope);
      }

      onRequireImplComplete?.call(v);

      return result;
    }

    final require = LuaFuncBuilder.create('require')
    .arg('path', StaticType.string)
    .returns(StaticType.table)
    .exec(call: exec);

    defGlobal(require).doc = LuaDoc(
      category: catRuntime,
      html: '''
      The runtime resolves the lua script identified by <code>path</code>, executes,
      and returns any values. This enables passing lua objects
      between files.
      <pre>
        <code class="language-lua">local f = require('fibonacci.lua')
        print(f(7)) -- prints 13
        </code>
      </pre>
      ''',
    );
  }

  void initStdIPairs() {
    ipairs() {
      final t = findVar('table');

      if (!(t?.isTable ?? false)) {
        final type = t?.typeinfo;
        throw 'Expected table input for ipairs(...). Was $type.';
      }

      int i = 1;
      t as LuaObject;

      return LuaFuncBuilder
        .create('closure')
        .exec(call: () {
          if(i > t.tableSize) return null;
          final ii = i++;
          return [ii, t.readField(ii)];
      });
    }

    final def = LuaFuncBuilder.create('ipairs')
    .arg('t', StaticType.table)
    .returns(typeKVIPair)
    .exec(call: ipairs);

    defGlobal(def).doc = LuaDoc(
      category: catRuntime,
      html: '''
      Enumerates over a lua table and returns a <code>{index, value}</code>
      pair. Used in for-loops where integer index is expected.
      ''',
    );
  }

  void initStdPairs() {
    pairs() {
      final t = findVar('table');

      if (!(t?.isTable ?? false)) {
        final type = t?.typeinfo;
        throw 'Expected table input for pairs(...). Was $type.';
      }

      int i = 1;
      t as LuaObject;

      final fields = t.fields ?? {};

      return LuaFuncBuilder
        .create('closure')
        .exec(call: () {
          // We loop because we must return a value
          // or null if the iterator has exhausted all
          // elements. If a field mapped by a key is nil,
          //it should be skipped, not returned.
          while(true) {
            if(i > fields.length) return null;
            final k = fields.keys.elementAt(i-1);
            i++;
            final v = fields[k];

            if(v?.isNil ?? true) continue;

            return [k,v];
          }
        });
    }

    final def = LuaFuncBuilder.create('pairs')
    .arg('t', StaticType.table)
    .returns(typeKVPair)
    .exec(call: pairs);

    defGlobal(def).doc = LuaDoc(
      category: catRuntime,
      html: '''
      Enumerates over a lua table and returns a <code>{key, value}</code>
      pair. Used in common for-loops.
      ''',
    );
  }

  void initStdNext() {
    next() {
      final t = findVar('table');

      if (!(t?.isTable ?? false)) {
        final type = t?.typeinfo;
        throw 'Expected table input for next(...). Was $type.';
      }

      t as LuaObject;

      final entries =
        t.fields?.entries
        .where((e) => e.value?.isNil == false)
        .toList(growable: false)
         ?? const [];

      final k = findVar('key')?.makeLuaRef();

      // Attempt to return the first key.
      if(k?.isNil ?? true) {
        final p = entries.firstOrNull;
        if(p == null) return null;
        return [p.key, p.value];
      }

      k!;

      for(int i = 0; i < entries.length; i++) {
        if(entries.elementAt(i).key == k.value) {
          final p = entries.elementAtOrNull(i+1);
          if(p == null) break;
          return [p.key, p.value];
        }
      }

      // Else, exhausted the fields.
      return null;
    }

    final defNext =
      LuaFuncBuilder.create('next')
      .arg('table', StaticType.table)
      .option('key', typeNonNullAny)
      .returns(typeKVPair)
      .exec(call: next);

    defGlobal(defNext).doc = LuaDoc(
      category: catRuntime,
      html: '''
      The <code>next</code> retrieves the next key-value pair in <code>table</code>.
      </br>
      When called with <code>nil</code> as the key, it returns the first key-value pair.
      </br>
      When called with a specific key, it returns the next pair in an arbitrary order.
      </br>
      If no more pairs exist, it returns <code>nil</code>.
      ''',
    );
  }

  void initStdTable() {
    defGlobal(
      LuaObject.tableFrom('table', [
        LuaFuncBuilder.create('insert')
          .arg('t', StaticType.table)
          .arg('position', StaticType.integer)
          .option('value', StaticType.any)
          .exec(
            call: () {
              LuaObject? tableData = findVar('t');

              if ((tableData?.isNil ?? true) || tableData!.isNotTable) {
                throw 'Expected table argument "t" for function.';
              }

              LuaObject? value = findVar('value');
              int? position;

              if (value?.isNil ?? true) {
                value = findVar('position');

                // Insert a nil value is a noop
                if (value == null) {
                  return LuaObject.nil('ret');
                }
              } else {
                final pos = findVar('position');
                position = pos?.valueAsInt();

                if ((pos?.isNil ?? true) || position == null) {
                  throw 'Expected integer "position" for function.';
                }
              }

              final int sz = tableData.tableSize;
              final int next = (position ?? sz) + 1;
              if (tableData.tableInsert(next, value!) == null) {
                throw 'Index out of bounds: $next with bounds of $sz.';
              }
            },
          )
        ..doc = LuaDoc(
          category: catRuntime,
          html: '''
          Inserts <code>value</code> into table <code>t</code> at <code>position</code>.<br/>
          <br/>
          If only two arguments are given, then the second argument becomes <code>value</code>
          and the <code>position</code> is determined to be the front of the table <code>t</code>.<br/>
          This is convenient to write stacks in lua.
          <pre><code class="language-lua">local t = {}
          table.insert(t, 1, "foo")
          -- is the same as
          table.insert(t, "foo")
          </code></pre>
          ''',
        ),
        LuaFuncBuilder.create('remove')
          .arg('t', StaticType.table)
          .arg('position', StaticType.integer)
          .returns(StaticType.any)
          .exec(
            call: () {
              LuaObject? tableData = findVar('t');

              if ((tableData?.isNil ?? true) || tableData!.isNotTable) {
                throw 'Expected table argument "t" for function.';
              }

              int? position = findVar('value')?.valueAsInt();

              if (position == null) {
                throw 'Expected integer "position" for function.';
              }

              return tableData.tableRemove(position);
            },
          ),
        ],
      ),
    ).doc = LuaDoc(
      category: catRuntime,
      html: '''
      Tables are to lua what classes are to other modern programming languages.<br/>
      They can also be used as lists.
      ''',
    );
  }

  void initStdPrint({StdPrintCallback? impl}) {
    exec() {
      tostring(LuaObject e) {
        final mm = e.readMetatable('__tostring')?.as<LuaObject>();
        if (mm == null) {
          return e.toString();
        }
        return callLuaFunction(mm, args: [e]).unpack();
      }

      impl?.call(findVarArgs()?.map(tostring).join(' ') ?? '');
    }

    final defPrint =
      LuaFuncBuilder
      .create('print')
      .varargs()
      .returns(StaticType.string)
      .exec(call: exec);

    defGlobal(defPrint).doc = LuaDoc(
      category: catRuntime,
      html: '''
          Converts a lua object to a string and then
          displays to console. See <a href="#tostring">tostring</a>.
          ''',
    );
  }

  void initStdMath() {
    math.Random rand = math.Random();

    final defMath =
        LuaObject.table('math', {
            'abs':
                LuaFuncBuilder.create('abs')
                    .arg('x', StaticType.number)
                    .returns(StaticType.number)
                    .exec(
                      call: () {
                        final x = findVar('x')?.valueAs<num>();
                        if (x == null) {
                          throw 'Expected number argument for "x".';
                        }
                        return x.abs();
                      },
                    )
                  ..doc = LuaDoc(
                    html: 'Returns the absolute value of <code>x</code>.',
                  ),
            'acos':
                LuaFuncBuilder.create('acos')
                    .arg('x', StaticType.number)
                    .returns(StaticType.number)
                    .exec(
                      call: () {
                        final x = findVar('x')?.valueAs<num>();
                        if (x == null) {
                          throw 'Expected number argument for "x".';
                        }
                        return math.acos(x);
                      },
                    )
                  ..doc = LuaDoc(
                    html:
                        'Returns the arc cosine of <code>x</code> (in radians).',
                  ),
            'asin':
                LuaFuncBuilder.create('asin')
                    .arg('x', StaticType.number)
                    .returns(StaticType.number)
                    .exec(
                      call: () {
                        final x = findVar('x')?.valueAs<num>();
                        if (x == null) {
                          throw 'Expected number argument for "x".';
                        }
                        return math.asin(x);
                      },
                    )
                  ..doc = LuaDoc(
                    html:
                        'Returns the arc sine of <code>x</code> (in radians).',
                  ),
            'atan':
                LuaFuncBuilder.create('atan')
                    .arg('x', StaticType.number)
                    .returns(StaticType.number)
                    .exec(
                      call: () {
                        final x = findVar('x')?.valueAs<num>();
                        if (x == null) {
                          throw 'Expected number argument for "x".';
                        }
                        return math.atan(x);
                      },
                    )
                  ..doc = LuaDoc(
                    html:
                        'Returns the arc tangent of <code>x</code> (in radians).',
                  ),
            'atan2':
                LuaFuncBuilder.create('atan2')
                    .arg('y', StaticType.number)
                    .arg('x', StaticType.number)
                    .returns(StaticType.number)
                    .exec(
                      call: () {
                        final y = findVar('y')?.valueAs<num>();
                        if (y == null) {
                          throw 'Expected number argument for "y".';
                        }

                        final x = findVar('x')?.valueAs<num>();
                        if (x == null) {
                          throw 'Expected number argument for "x".';
                        }

                        return math.atan2(y, x);
                      },
                    )
                  ..doc = LuaDoc(
                    html: '''
                        Returns the arc tangent of <code>y/x</code> (in radians), but 
                        uses the signs of both parameters to find the quadrant of the result. 
                        It also handles correctly the case of <code>x=0</code>.''',
                  ),
            'ceil':
                LuaFuncBuilder.create('ceil')
                    .arg('x', StaticType.number)
                    .returns(StaticType.integer)
                    .exec(
                      call: () {
                        final x = findVar('x')?.valueAs<num>();
                        if (x == null) {
                          throw 'Expected number argument for "x".';
                        }
                        return x.ceil();
                      },
                    )
                  ..doc = LuaDoc(
                    html:
                        'Returns the smallest integer larger than or equal to <code>x</code>.',
                  ),
            'cos':
                LuaFuncBuilder.create('cos')
                    .arg('x', StaticType.number)
                    .returns(StaticType.number)
                    .exec(
                      call: () {
                        final x = findVar('x')?.valueAs<num>();
                        if (x == null) {
                          throw 'Expected number argument for "x".';
                        }
                        return math.cos(x);
                      },
                    )
                  ..doc = LuaDoc(
                    html: 'Returns the cosine of <code>x</code> (in radians).',
                  ),
            'sin':
                LuaFuncBuilder.create('sin')
                    .arg('x',StaticType.number)
                    .returns(StaticType.number)
                    .exec(
                      call: () {
                        final x = findVar('x')?.valueAs<num>();
                        if (x == null) {
                          throw 'Expected number argument for "x".';
                        }
                        return math.sin(x);
                      },
                    )
                  ..doc = LuaDoc(
                    html: 'Returns the sine of <code>x</code> (in radians).',
                  ),
            'tan':
                LuaFuncBuilder.create('tan')
                    .arg('x', StaticType.number)
                    .returns(StaticType.number)
                    .exec(
                      call: () {
                        final x = findVar('x')?.valueAs<num>();
                        if (x == null) {
                          throw 'Expected number argument for "x".';
                        }
                        return math.tan(x);
                      },
                    )
                  ..doc = LuaDoc(
                    html: 'Returns the tangent of <code>x</code> (in radians).',
                  ),
            'cosh':
                LuaFuncBuilder.create('cosh')
                    .arg('x', StaticType.number)
                    .returns(StaticType.number)
                    .exec(
                      call: () {
                        final x = findVar('x')?.valueAs<num>();
                        if (x == null) {
                          throw 'Expected number argument for "x".';
                        }
                        return (math.exp(x) + math.exp(-x)) * 0.5;
                      },
                    )
                  ..doc = LuaDoc(
                    html: 'Returns the hyperbolic cosine of <code>x</code>.',
                  ),
            'sinh':
                LuaFuncBuilder.create('sinh')
                    .arg('x', StaticType.number)
                    .returns(StaticType.number)
                    .exec(
                      call: () {
                        final x = findVar('x')?.valueAs<num>();
                        if (x == null) {
                          throw 'Expected number argument for "x".';
                        }
                        return (math.exp(x) - math.exp(-x)) * 0.5;
                      },
                    )
                  ..doc = LuaDoc(
                    html: 'Returns the hyperbolic sine of <code>x</code>.',
                  ),
            'tanh':
                LuaFuncBuilder.create('tanh')
                    .arg('x', StaticType.number)
                    .returns(StaticType.number)
                    .exec(
                      call: () {
                        final x = findVar('x')?.valueAs<num>();
                        if (x == null) {
                          throw 'Expected number argument for "x".';
                        }
                        final expPos = math.exp(x);
                        final expNeg = math.exp(-x);
                        return (expPos - expNeg) / (expPos + expNeg);
                      },
                    )
                  ..doc = LuaDoc(
                    html: 'Returns the hyperbolic tangent of <code>x</code>.',
                  ),
            'deg':
                LuaFuncBuilder.create('deg')
                    .arg('x', StaticType.number)
                    .returns(StaticType.number)
                    .exec(
                      call: () {
                        final x = findVar('x')?.valueAs<num>();
                        if (x == null) {
                          throw 'Expected number argument for "x".';
                        }
                        return x * 180.0 / math.pi;
                      },
                    )
                  ..doc = LuaDoc(
                    html:
                        'Returns the angle <code>x</code> from radians into degrees.',
                  ),
            'rad':
                LuaFuncBuilder.create('rad')
                    .arg('x', StaticType.number)
                    .returns(StaticType.number)
                    .exec(
                      call: () {
                        final x = findVar('x')?.valueAs<num>();
                        if (x == null) {
                          throw 'Expected number argument for "x".';
                        }
                        return x * math.pi / 180.0;
                      },
                    )
                  ..doc = LuaDoc(
                    html:
                        'Returns the angle <code>x</code> from degrees into radians.',
                  ),
            'exp':
                LuaFuncBuilder.create('exp')
                    .arg('x', StaticType.number)
                    .returns(StaticType.number)
                    .exec(
                      call: () {
                        final x = findVar('x')?.valueAs<num>();
                        if (x == null) {
                          throw 'Expected number argument for "x".';
                        }
                        return math.exp(x);
                      },
                    )
                  ..doc = LuaDoc(html: 'Returns the value <code>e^x</code>.'),
            'floor':
                LuaFuncBuilder.create('floor')
                    .arg('x', StaticType.number)
                    .returns(StaticType.integer)
                    .exec(
                      call: () {
                        final x = findVar('x')?.valueAs<num>();
                        if (x == null) {
                          throw 'Expected number argument for "x".';
                        }
                        return x.floor();
                      },
                    )
                  ..doc = LuaDoc(
                    html:
                        'Returns the largest integer smaller than or equal to <code>x</code>.',
                  ),
            'fmod':
                LuaFuncBuilder.create('fmod')
                    .arg('x', StaticType.number)
                    .arg('y', StaticType.number)
                    .returns(StaticType.integer)
                    .exec(
                      call: () {
                        final x = findVar('x')?.valueAs<num>();
                        if (x == null) {
                          throw 'Expected number argument for "x".';
                        }
                        final y = findVar('y')?.valueAs<num>();
                        if (y == null) {
                          throw 'Expected number argument for "y".';
                        }
                        if (y == 0) {
                          throw 'Division by zero in fmod.';
                        }

                        return x - (x / y).truncateToDouble() * y;
                      },
                    )
                  ..doc = LuaDoc(
                    html: '''Returns the remainder of the division of
                        <code>x</code> by <code>y</code> that rounds the quotient towards zero.''',
                  ),
            'ldexp':
                LuaFuncBuilder.create('ldexp')
                    .arg('m', StaticType.number)
                    .arg('n', StaticType.number)
                    .returns(StaticType.number)
                    .exec(
                      call: () {
                        final m = findVar('m')?.valueAs<num>();
                        final n = findVar('n')?.valueAs<num>();

                        if (m == null || n == null) {
                          throw 'Expected "m" and "n" to be numbers.';
                        }

                        return m * math.pow(2, n);
                      },
                    )
                  ..doc = LuaDoc(html: 'Returns <code>m*2e</code>.'),
            'frexp':
                LuaFuncBuilder.create('frexp')
                    .arg('x', StaticType.number)
                    .returns(StaticType.tuple([StaticType.integer, StaticType.number]))
                    .exec(
                      call: () {
                        final x = findVar('x')?.valueAs<num>();
                        if (x == null) {
                          throw 'Expected number argument for "x".';
                        }

                        if (x == 0.0 || x.isNaN || x.isInfinite) {
                          return [x, 0];
                        }

                        final bool isNegative = x < 0;
                        num absX = isNegative ? -x : x;
                        int exponent = 0;

                        if (absX >= 1.0) {
                          while (absX >= 1.0) {
                            absX /= 2.0;
                            exponent++;
                          }
                        } else if (absX < 0.5) {
                          while (absX < 0.5) {
                            absX *= 2.0;
                            exponent--;
                          }
                        }

                        return [isNegative ? -absX : absX, exponent];
                      },
                    )
                  ..doc = LuaDoc(
                    html:
                        '''Returns <code>m</code> and <code>e</code> such that <code>x = m*2e</code>, 
                        <code>e</code> is an integer and the absolute value of <code>m</code> is in the range 
                        <code>[0.5, 1)</code> or zero when <code>x</code> is zero.''',
                  ),
            'log':
                LuaFuncBuilder.create('log')
                    .arg('x', StaticType.number)
                    .returns(StaticType.number)
                    .exec(
                      call: () {
                        final x = findVar('x')?.valueAs<num>();
                        if (x == null) {
                          throw 'Expected number argument for "x".';
                        }
                        if (x <= 0) return double.nan;
                        return math.log(x);
                      },
                    )
                  ..doc = LuaDoc(
                    html: 'Returns the natural logarithm of <code>x</code>.',
                  ),
            'log10':
                LuaFuncBuilder.create('log10')
                    .arg('x', StaticType.number)
                    .returns(StaticType.number)
                    .exec(
                      call: () {
                        final x = findVar('x')?.valueAs<num>();
                        if (x == null) {
                          throw 'Expected number argument for "x".';
                        }
                        if (x <= 0) return double.nan;
                        return math.log(x) / math.ln10;
                      },
                    )
                  ..doc = LuaDoc(
                    html: 'Returns the base-10 logarithm of <code>x</code>.',
                  ),
            'pow':
                LuaFuncBuilder.create('pow')
                    .arg('x', StaticType.number)
                    .arg('y', StaticType.number)
                    .returns(StaticType.number)
                    .exec(
                      call: () {
                        final x = findVar('x')?.valueAs<num>();
                        if (x == null) {
                          throw 'Expected number argument for "x".';
                        }

                        final y = findVar('y')?.valueAs<num>();
                        if (y == null) {
                          throw 'Expected number argument for "y".';
                        }

                        return math.pow(x, y);
                      },
                    )
                  ..doc = LuaDoc(html: 'Returns <code>x^y</code>.'),
            'sqrt':
                LuaFuncBuilder.create('sqrt')
                    .arg('x', StaticType.number)
                    .returns(StaticType.number)
                    .exec(
                      call: () {
                        final x = findVar('x')?.valueAs<num>();
                        if (x == null) {
                          throw 'Expected number arguments only.';
                        }
                        return math.sqrt(x);
                      },
                    )
                  ..doc = LuaDoc(
                    html: 'Returns the square root of <code>x</code>.',
                  ),
            'max':
                LuaFuncBuilder.create('max')
                    .arg('x',StaticType.number)
                    .varargs(StaticType.number)
                    .returns(StaticType.number)
                    .exec(
                      call: () {
                        final x = findVar('x')?.valueAs<num>();
                        if (x == null) {
                          throw 'Expected number arguments only.';
                        }

                        final varargs = findVarArgs()
                            ?.map(
                              (e) => switch (e.valueAs<num>()) {
                                final num n => n,
                                _ => throw 'Expected number arguments only.',
                              },
                            )
                            .toList();

                        if ((varargs ?? []).isEmpty) return x;

                        return varargs!.fold(x, (v, n) => math.max(v, n));
                      },
                    )
                  ..doc = LuaDoc(
                    html: 'Returns the maximum value among its arguments.',
                  ),
            'min':
                LuaFuncBuilder.create('min')
                    .arg('x', StaticType.number)
                    .varargs(StaticType.number)
                    .returns(StaticType.number)
                    .exec(
                      call: () {
                        final x = findVar('x')?.valueAs<num>();
                        if (x == null) {
                          throw 'Expected number arguments only.';
                        }

                        final varargs = findVarArgs()
                            ?.map(
                              (e) => switch (e.valueAs<num>()) {
                                final num n => n,
                                _ => throw 'Expected number arguments only.',
                              },
                            )
                            .toList();

                        if ((varargs ?? []).isEmpty) return x;

                        return varargs!.fold(x, (v, n) => math.min(v, n));
                      },
                    )
                  ..doc = LuaDoc(
                    html: 'Returns the minimum value among its arguments.',
                  ),
            'randomseed':
                LuaFuncBuilder.create('randomseed')
                    .arg('x', StaticType.number)
                    .returns(StaticType.number)
                    .exec(
                      call: () {
                        final x = findVar('x')?.valueAs<num>();
                        if (x == null) {
                          throw 'Expected number argument for "x".';
                        }
                        rand = math.Random(x.toInt());
                      },
                    )
                  ..doc = LuaDoc(
                    html:
                        '''Sets <code>x</code> as the seed for the pseudo-random generator.
                        Identical seeds produce identical sequences of numbers.''',
                  ),
            'random':
                LuaFuncBuilder.create('random')
                    .option('m', StaticType.number)
                    .option('n', StaticType.number)
                    .returns(typeNumberOrInt)
                    .exec(
                      call: () {
                        final m = findVar('m')?.valueAs<num>()?.toInt();
                        final n = findVar('n')?.valueAs<num>()?.toInt();

                        if (m != null) {
                          if (n != null) {
                            final m0 = math.min(m, n);
                            final n0 = math.max(m, n);
                            return rand.nextInt(n0 - m0) + m0 + 1;
                          } else {
                            return rand.nextInt(m) + 1;
                          }
                        }

                        return rand.nextDouble();
                      },
                    )
                  ..doc = LuaDoc(
                    html:
                        '''When called without arguments, returns a uniform pseudo-random 
                        real number in the range <code>[0,1)</code>.
                        </br>
                        When called with an integer number <code>m</code>, random returns a 
                        uniform pseudo-random integer in the range <code>[1, m]</code>.
                        </br>
                        When called with two integer numbers <code>m</code> and <code>n</code>,
                        returns a uniform pseudo-random integer in the range <code>[m, n]</code>.''',
                  ),
          })
          ..doc = LuaDoc(
            category: catModules,
            html: '''
            The lua runtime math library.
            ''',
          );

    defMath.writeFieldFrom(
      LuaObject.variable('huge', double.maxFinite.toInt())
        ..doc = LuaDoc(
          html:
              'The value <code>HUGE_VAL</code>, a value larger than or equal to any other numerical value.',
        ),
    );

    defMath.writeFieldFrom(
      LuaObject.variable('pi', math.pi)..doc = LuaDoc(html: 'The value of π.'),
    );

    defGlobal(defMath);
  }

  void initStdCoroutines({required CoroutineCallbacks impl}) {
    coroutineImpls = impl;
    final defCoroutine = LuaObject.tableFrom('coroutine', [
      LuaFuncBuilder.create('create')
          .arg('fn', StaticType.function())
          .returns(StaticType.thread)
          .exec(
            call: () {
              final fn = findVar('fn');
              if (fn is LuaObject && fn.isFunc) {
                final int addr = impl.onCoroutineCreate.call(fn);
                return LuaThread(addr).toLua('co');
              }

              final t = switch (fn) {
                null => 'nil',
                final LuaObject o => o.luaTypeInfo,
              };

              throw 'Expected function for coroutine. Found $t.';
            },
          )
        ..doc = LuaDoc(
          html: '''
          Creates a new coroutine with a function <code>fn</code> and returns an object 
          of type <code>thread</code>.
          ''',
        ),
      LuaFuncBuilder.create('resume')
          .arg('co', StaticType.thread)
          .varargs()
          .returns(StaticType.any)
          .exec(
            call: () {
              final co = findVar('co');
              final vs = findVarArgs();
              if (co?.isThread ?? false) {
                final thread = co!.value as LuaThread;
                return impl.onCoroutineResume.call(thread.addr, vs ?? []);
              }

              throw 'Expected coroutine for "resume".';
            },
          )
        ..doc = LuaDoc(
          html: '''
          Resumes the coroutine <code>co</code> and passes the parameters if any. 
          It returns the status of operation and optional other return values.
          ''',
        ),
      LuaFuncBuilder.create('yield')
      .varargs()
      .returns(StaticType.any)
      .exec(
          call: () {
            final vs = findVarArgs();
            return impl.onCoroutineYield.call(vs ?? []);
          },
        )
        ..doc = LuaDoc(
          html: '''
          Suspends the running coroutine. The optional parameters passed to this 
          method acts as additional return values to the resume function.
          ''',
        ),
      LuaFuncBuilder.create('status')
          .arg('co', StaticType.thread)
          .returns(StaticType.string)
          .exec(
            call: () {
              final co = findVar('co');
              if (co?.isThread ?? false) {
                final thread = co!.value as LuaThread;
                return impl.onCoroutineStatus.call(thread.addr).toLuaRet();
              }

              throw 'Expected coroutine for "status".';
            },
          )
        ..doc = LuaDoc(
          html: '''
          Returns one of the values: <code>running</code>, <code>normal</code>, 
          <code>suspended</code>, or <code>dead</code> based on the state of the coroutine.
          ''',
        ),
    ]);

    defGlobal(defCoroutine).doc = LuaDoc(
      category: catRuntime,
      html: '''
      Lua offers asymmetric coroutines as a way to reason about statefulness without
      resorting to bloated abstractions to keep track of state and execution.
      ''',
    );
  }

  /// Defines the following misc. utilities:
  /// - pcall
  /// - xpcall
  /// - tonumber
  void initMiscRuntime() {
    pcall() {
      final fn = findVar('fn')?.toLuaRet();
      if (fn == null || fn.isNotFunc) {
        throw 'pcall expects a function argument!';
      }

      String err = '';
      except(e) {
        err = e.toString();
      }

      final results = callLuaFunction(fn, onException: except);

      if (err.isNotEmpty) {
        return [false.toLuaRet(), err.toLuaRet()];
      }

      // OK
      return [true.toLuaRet(), ...results];
    }

    defGlobal(
      LuaFuncBuilder.create('pcall')
      .arg('fn', StaticType.function([], StaticType.any))
      .returns(typePCallResults)
      .exec(call: pcall),
    ).doc = LuaDoc(
      category: catRuntime,
      html: '''
        The <code>pcall</code> function calls its first argument in protected mode,
        so that it catches any errors while the function is running. If there are no errors,
        <code>pcall</code> returns <code>true</code> plus any values returned by the call.
        Otherwise, it returns <code>false</code> plus the error message.'
        ''',
    );

    defGlobal(
      LuaFuncBuilder
      .create('xpcall')
      .arg('fn', StaticType.function([], StaticType.any))
      .returns(typePCallResults)
      .exec(call: pcall),
    ).doc = LuaDoc(
      category: catRuntime,
      html: '''
      This lua runtime does not support the debug library nor stack traces at runtime.
      Therefore the function <code>xpcall</code> is another name for <code>pcall</code>.
      They do the same thing.
      ''',
    );

    tonumber() {
      final s = findVar('v')?.valueAs<String>();
      if(s == null) {
        return null;
      }

      final LuaObject? b = findVar('base');

      if(!s.contains('.')) {
        int radix = 10;
        if(b != null) {
          final int? bb = b.valueAsInt();
          if(bb == null) {
            throw 'Base expected to be an integer.';
          }
          radix = bb;
        }
        return int.tryParse(s, radix: radix);
      }

      if(b != null) return null;

      return double.tryParse(s);
    }

    defGlobal(
      LuaFuncBuilder
      .create('tonumber')
      .arg('v', StaticType.string)
      .option('base', StaticType.integer)
      .returns(typeIntOrNil)
      .exec(call: tonumber),
    ).doc = LuaDoc(
      category: catRuntime,
      html: '''
      Converts a string <code>v</code> into a number. Optional <code>base</code>
      converts strictly integers to that base if provided. Default base is <code>10</code>.
      Real numbers cannot have a base and will return <code>nil</code> if provided.
      ''',
    );
  }
}
