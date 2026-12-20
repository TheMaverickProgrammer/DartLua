import 'package:puredartlua/lua/passes/lexer.dart';
import 'package:puredartlua/lua/visitors/runtime/luaobject.dart';

/// Base grammar node.
abstract class Stmt {
  R accept<R>(Visitor<R> v);

  Stmt(this.token);

  Token token;
}

/// The entry node of any lua program.
/// A program is a collection of [stmts].
class AST extends Stmt {
  List<Stmt> stmts;

  AST(super.token, this.stmts);

  @override
  R accept<R>(Visitor<R> v) => v.visitAST(this);
}

/// This node tells the grammar how to
/// compose a function's argument list.
///
/// If a parameter [isOptional], then the
/// runtime won't include its count in the
/// call expression.
///
/// Additionally. [isOptional] will decorate
/// this parameter in the generated docs.
class DeclArg extends Stmt {
  /// Optional parameters must be last.
  /// Undefined behavior will follow if this rule is not.
  final bool isOptional;

  Token get id => super.token;

  final StaticType _staticTypeInfo;

  DeclArg(super.token, {this.isOptional = false, StaticType? staticTypeInfo})
  : _staticTypeInfo = staticTypeInfo ?? StaticType.any;

  /// Shorthand for [id.lexeme].
  String get lexeme => id.lexeme;

  String get fqn => switch(staticTypeInfo.meta) {
    StaticTypeMeta.varargs => staticTypeInfo.fqn,
    _ => '$lexeme: ${staticTypeInfo.fqn}',
  };

  StaticType get staticTypeInfo => _staticTypeInfo;

  @override
  R accept<R>(Visitor<R> v) => v.visitDeclArg(this);
}

/// This represents a variable declaration in lua.
/// The variable name will be [id]. It may have
/// initialization terms provided by [init].
class DeclVar extends Stmt {
  /// The [MathExpr] to eval and assign to this variable.
  final MathExpr? init;

  /// An optional attribute given to this variable.
  final Token? attr;

  /// Shorthand to abtain the underlining id lexeme.
  Token get id => super.token;

  /// Convenience to construct nil lua grammar node.
  DeclVar.initNil(super.token, {this.attr}) : init = null;

  /// Constructor expects a [value]. If constructing
  /// a nil variable, see [DeclVar.initNil].
  DeclVar.initValue(super.token, {required MathExpr value, this.attr}) : init = value;

  @override
  R accept<R>(Visitor<R> v) => v.visitDeclVar(this);
}

/// Lua supports multivariable assignment.
/// Therefore it supports multivariable declarations.
/// The values are determined at runtime and follow
/// the specification here:
/// https://www.lua.org/pil/5.1.html
class DeclMultiVar extends Stmt {
  /// The list of [DeclVar] nodes.
  final List<DeclVar> vars;
  final List<MathExpr> vals;
  final bool local;

  DeclMultiVar._(super.token, this.vars, this.vals, this.local);

  /// Convenience constructor.
  /// See [DeclVar].
  factory DeclMultiVar.initNils(List<Token> vars, List<Token?> attrs, [bool local = false]) {
    return DeclMultiVar._(
      vars.first,
      vars.map((e) => DeclVar.initNil(e)).toList(growable: false),
      [], // vals
      local,
    );
  }

  /// Transforms tokens into [DeclVar] statements forwarding
  /// the corresponding [attrs] and [valus] element each.
  factory DeclMultiVar.initVals(
    List<Token> vars,
    List<Token?> attrs,
    List<MathExpr> vals,
    [bool local = false]
    ) {
    assert(vars.length == attrs.length);

    final List<DeclVar> vs = [];
    for(int i = 0; i < vars.length; i++) {
      vs.add(DeclVar.initNil(vars[i], attr: attrs[i]));
    }

    return DeclMultiVar._(
      vars.first,
      vs,
      vals,
      local,
    );
  }

  @override
  R accept<R>(Visitor<R> v) => v.visitDeclMultiVar(this);
}

/// Represents a linked list of conditional statements.
/// Consider the chain if -> elif -> elif -> else.
/// Therefore else statements are [IfStmt] without an [expr].
/// See [IfStmt.terminalElse] constructor.
class IfStmt extends Stmt {
  final MathExpr? expr;
  final IfStmt? nextIfStmt;
  final bool isTerminalElse;
  final List<Stmt> body;

  IfStmt(
    super.token, {
    required MathExpr this.expr,
    required this.body,
    this.nextIfStmt,
  }) : isTerminalElse = false;

  IfStmt.terminalElse(super.token, {required this.body})
    : isTerminalElse = true,
      expr = null,
      nextIfStmt = null;

  @override
  R accept<R>(Visitor<R> v) => v.visitIfStmt(this);
}

/// Lua do-block grammar node.
class DoBlockStmt extends Stmt {
  final List<Stmt> body;

  DoBlockStmt(super.token, {required this.body});

  @override
  R accept<R>(Visitor<R> v) => v.visitDoBlockStmt(this);
}

/// Lua while-do loop grammar node.
class WhileLoopStmt extends Stmt {
  /// The conditional.
  final MathExpr expr;

  /// The body of code to visit if [expr] is truthy.
  final List<Stmt> body;

  WhileLoopStmt(super.token, {required this.expr, required this.body});

  @override
  R accept<R>(Visitor<R> v) => v.visitWhileLoopStmt(this);
}

/// The step-wise variant of lua's for-loop control structure.
class ForLoopStmt extends Stmt {
  /// The control term begins as an assignment.
  final AssignStmt control;

  /// Step-wise for-loops increase by [stepExpr]
  /// and the [body] executes until [control]
  /// reaches or exceeds [endExpr].
  final MathExpr endExpr, stepExpr;

  /// The body of code to visit.
  final List<Stmt> body;

  /// Convenience method to return all non-null expressions.
  List<Stmt> get exprList => [control, endExpr, stepExpr].nonNulls.toList();

  ForLoopStmt(
    super.token, {
    required this.control,
    required this.endExpr,
    required this.stepExpr,
    required this.body,
  });

  @override
  R accept<R>(Visitor<R> v) => v.visitForLoopStmt(this);
}

/// The generic variant of lua's for-loop control structure.
/// Unlike the step-wise variant, this evaluates [exprs]
/// and stores them in [vars] following the multi-variable
/// assignment rules in this language. That is, if there are
/// too many returned results and not enough vars, then
/// the remaining vars will be nil.
class ForIterLoopStmt extends Stmt {
  /// The list of variables.
  final List<Token> vars;

  /// The list of expressions.
  final List<MathExpr> exprs;

  /// The body of code to visit.
  final List<Stmt> body;

  ForIterLoopStmt(
    super.token, {
    required this.vars,
    required this.exprs,
    required this.body,
  });

  @override
  R accept<R>(Visitor<R> v) => v.visitForIterLoopStmt(this);
}

/// Similar to a while-loop but conditional
/// expression [untilExpr] is the termination condition.
class RepeatUntilLoopStmt extends Stmt {
  /// Termination condition expression.
  final MathExpr untilExpr;

  /// The body of code to visit.
  final List<Stmt> body;

  RepeatUntilLoopStmt(
    super.token, {
    required this.untilExpr,
    required this.body,
  });

  @override
  R accept<R>(Visitor<R> v) => v.visitRepeatUntilLoopStmt(this);
}

/// Represents the keyword 'return' in lua.
/// This keyword can return whole expressions
/// comma separated. See [values].
class ReturnStmt extends Stmt {
  final List<MathExpr> values;

  ReturnStmt(super.token, this.values);

  @override
  R accept<R>(Visitor<R> v) => v.visitReturnStmt(this);
}

/// Represents the keyword 'break' in lua.
class BreakStmt extends Stmt {
  BreakStmt(super.token);

  @override
  R accept<R>(Visitor<R> v) => v.visitBreakStmt(this);
}

/// Represents the 'goto' keyword in lua.
/// https://www.lua.org/manual/5.5/manual.html#3.3.4
class GotoStmt extends Stmt {
  /// The Name to jump to.
  final RawExpr expr;
  GotoStmt(super.token, this.expr);

  @override
  R accept<R>(Visitor<R> v) => v.visitGotoStmt(this);
}

/// Represents labels which goto statements use.
class GotoLabelStmt extends Stmt {
  /// The Name for the jump.
  GotoLabelStmt(super.token);

  Token get label => token;

  @override
  R accept<R>(Visitor<R> v) => v.visitGotoLabelStmt(this);
}

abstract class MathExpr extends Stmt {
  Token get op => token;

  MathExpr(super.token);
}

/// Function declarations can be assigned to variables
/// and are therefore math expressions.
class FuncExpr extends MathExpr {
  /// The lexeme and pos in the doc.
  final List<RawExpr> idParts;
  final List<DeclArg> args;
  final List<Stmt> body;
  final StaticType returnType;
  /// Whether or not this function was declare
  /// with 'local' keyword.
  final bool local;

  /// Functions that are declared without an
  /// [id] are anonymous functions.
  bool get isAnonymous => idParts.isEmpty;

  /// The identifier for this function.
  /// Generally the name of the function in scope.
  /// It can be composed of a chain of memory access
  /// expressions. e.g. `foo:bar().doh`.
  String get id => idParts.map((e) => e.token.lexeme).join('.');

  // Returns the static type info of this function definition.
  StaticType get staticTypeInfo =>
    StaticType('function (${args.map((e)=>e.fqn).join(',')}): ${returnType.fqn}');

  /// Convenience method to generate html stubs
  /// when generating documentation.
  /// [withType] is false by default.
  /// If set to true, every parameter in the function parameter list
  /// will contain static type information to the right of them in the
  /// following form: `a: T`.
  /// If [staticTypeTips] mapping is provided, then mapped string
  /// will appear as a tool-tip attribute.
  String argsHtml({bool withType = false, StaticTypeTips? tips}) {
    String html = '';
    int brackets = 0;
    for (final DeclArg arg in args) {
      final String lexeme = arg.lexeme;
      final String typeInfo = arg.staticTypeInfo.toString();
      final String type = switch(withType) {
        false => '',
        true => switch(tips?[arg.staticTypeInfo]) {
            null => typeInfo,
            final String s => '<span class="arg-type" data-tooltip="$s">$typeInfo</span>'
          }
      };

      a(String s) => switch(arg.staticTypeInfo.meta) {
        StaticTypeMeta.varargs => '<span class="arg">$type</span>',
        _ => '<span class="arg">$s: $type</span>',
      };

      decorate(String s) {
        if (arg.isOptional) {
          brackets++;
          return '[$s';
        }
        return s;
      }

      html = switch (html.isEmpty) {
        true => decorate(a(lexeme)),
        false => '$html ${decorate(', ${a(lexeme)}')}',
      };
    }

    while (brackets-- > 0) {
      html = '$html]';
    }

    return '($html)';
  }

  String returnHtml({bool withType = false, StaticTypeTips? tips}) {
    if(!withType) return '';

    render(StaticType t) {
      final String? tip = tips?[t];
      if(tip == null) {
        String out;
        if(t.meta == StaticTypeMeta.tuple) {
          out = t.args.map((e) => render(e)).join(', ');
          return '<span class="arg">($out)</span>';
        } else if(t.meta == StaticTypeMeta.and) {
          out = t.args.map((e) => render(e)).join(' } ');
          return '<span class="arg">$out</span>';
        } if(t.meta == StaticTypeMeta.and) {
          out = t.args.map((e) => render(e)).join(' & ');
          return '<span class="arg">$out</span>';
        } if(t.meta == StaticTypeMeta.list) {
          out = t.args.map((e) => render(e)).join();
          return '<span class="arg">[]$out</span>';
        } if(t.meta == StaticTypeMeta.not) {
          out = t.args.map((e) => render(e)).join();
          return '<span class="arg">¬$out</span>';
        }
        // else
        return '<span class="arg-type">$t</span>';
      } else {
        return '<span class="arg-type" data-tooltip="$tip">$t</span>';
      }
    }

    return ' &rarr; ${render(returnType)}</span>';
  }

  /// Construct a function with an [id].
  FuncExpr.named(
    super.token, {
    required this.body,
    required this.args,
    required this.idParts,
    this.returnType = StaticType.any,
  }) : local = false;

  /// Construct a function without an [id].
  FuncExpr.anonymous(super.token, {
    required this.body, 
    required this.args,
    this.returnType = StaticType.any,
    })
    : idParts = [],
      local = false;

  /// Constructs a local function out of [from].
  FuncExpr.local(FuncExpr from)
    : idParts = from.idParts,
      body = from.body,
      args = from.args,
      returnType = from.returnType,
      local = true,
      super(from.token);

  @override
  R accept<R>(Visitor<R> v) => v.visitFuncExpr(this);
}

/// Represents identifiers in lua.
/// Anything that is not a keyword or an expression
/// is likely an identifier like a variable name or
/// table fields. The spec defines labels as identifiers
/// but those are encoded in this lib by [GotoLabelStmt].
class RawExpr extends MathExpr {
  RawExpr(super.token);

  @override
  R accept<R>(Visitor<R> v) => v.visitRawExpr(this);
}

/// The token for 'self'.
/// While not a keyword in lua,
/// it is encoded as one in this lib
/// for convenience.
class SelfExpr extends MathExpr {
  SelfExpr(super.token);

  @override
  R accept<R>(Visitor<R> v) => v.visitSelfExpr(this);
}

/// Any binary expression (lhs op rhs) is encoded by this node.
/// [op] is the operator used on [lhs] and [rhs] expressions.
class BinaryExpr extends MathExpr {
  final MathExpr lhs;
  final MathExpr rhs;

  BinaryExpr(super.token, {required this.lhs, required this.rhs});

  @override
  R accept<R>(Visitor<R> v) => v.visitBinaryExpr(this);
}

/// Any tightly bound unary [prefix] is encoded by this node.
class UnaryExpr extends MathExpr {
  final MathExpr rhs;

  Token get prefix => token;

  UnaryExpr(super.token, {required this.rhs});

  @override
  R accept<R>(Visitor<R> v) => v.visitUnaryExpr(this);
}

/// Memory access on a variable is in the form of
/// - a field using the dot operator
/// - a table using the brackets [...]
/// - a function call using parens (...)
enum MemoryAccessType { field, table, call }

/// Memory access node encodes which operator [op]
/// was used, the [callee] resolved on the left-hand side,
/// the [type] for convenience, and the input [args].
class MemoryAccess extends MathExpr {
  final MathExpr callee;
  final MemoryAccessType type;
  final List<MathExpr> args;

  /// True if [op]'s [TokenType] is [TokenType.kColon].
  /// False otherwise.
  bool get isSelfFwd => op.type == TokenType.kColon;

  /// If this grammar is used to obtain a field,
  /// then the first entry of [args] has the field.
  MathExpr? get field => args.firstOrNull;

  /// Constructor to encode [field] access on a var [callee].
  MemoryAccess.field(super.token, this.callee, MathExpr field)
    : type = MemoryAccessType.field,
      args = [field];

  /// Constructor to encode table lookup by [key] on [callee].
  MemoryAccess.table(super.token, this.callee, MathExpr key)
    : type = MemoryAccessType.table,
      args = [key];

  /// Constructor to encode function calls on [callee] with [args].
  MemoryAccess.call(super.token, this.callee, this.args)
    : type = MemoryAccessType.call;

  @override
  R accept<R>(Visitor<R> v) => v.visitMemoryAccess(this);
}

/// Variables can be reassigned. This node encodes this operation.
/// Note that it is not a math expr and cannot be used to
/// return assignments as values.
class AssignStmt extends Stmt {
  final Stmt lhs;
  final Stmt rhs;

  AssignStmt(super.token, {required this.lhs, required this.rhs});

  @override
  R accept<R>(Visitor<R> v) => v.visitAssignStmt(this);
}

/// Like [DeclMultiVar], multiple variables can be reassigned at once.
/// Note that it is not a math expr and cannot be used to
/// return assignments as values.
class AssignMultiStmt extends Stmt {
  final List<Stmt> lhs;
  final List<Stmt> rhs;

  /// See: https://www.lua.org/manual/5.5/manual.html#3.4.12
  factory AssignMultiStmt.resize(
    Token op, {
    required List<Stmt> lhs,
    required List<Stmt> rhs,
  }) {
    final int len = lhs.length;
    final int other = rhs.length;
    List<Stmt> newRhs = [];

    for (int i = 0; i < len; i++) {
      if (i >= other) {
        newRhs.add(NilLiteral(Token.synthesized('multires_$i')));
        continue;
      }
      newRhs.add(rhs[i]);
    }
    return AssignMultiStmt._(op, lhs, rhs);
  }

  AssignMultiStmt._(super.token, this.lhs, this.rhs);

  @override
  R accept<R>(Visitor<R> v) => v.visitAssignMultiStmt(this);
}

/// Group expressions are expressions wrapped in parents (...).
class GroupExpr extends MathExpr {
  final MathExpr expr;

  GroupExpr(super.token, this.expr);

  @override
  R accept<R>(Visitor<R> v) => v.visitGroupExpr(this);
}

/// In Lua, the not operator is used to negate a boolean value,
/// meaning it converts true to false and false to true.
class NotExpr extends MathExpr {
  final MathExpr expr;

  NotExpr(super.token, this.expr);

  @override
  R accept<R>(Visitor<R> v) => v.visitNotExpr(this);
}

/// [BooleanLiteral.asTrue] encodes the literal `true`.
/// [BooleanLiteral.asFalse] encodes the literal `false`.
class BooleanLiteral extends MathExpr {
  final bool value;

  BooleanLiteral.asTrue(super.token) : value = true;
  BooleanLiteral.asFalse(super.token) : value = false;

  @override
  R accept<R>(Visitor<R> v) => v.visitBooleanLiteral(this);
}

/// Integers and real literals are encoded as this node.
class NumberLiteral extends MathExpr {
  final double value;
  NumberLiteral(super.token, {required this.value});

  @override
  R accept<R>(Visitor<R> v) => v.visitNumberLiteral(this);
}

/// String literals are encoded as this node.
class StringLiteral extends MathExpr {
  final String value;
  StringLiteral(super.token, {required this.value});

  @override
  R accept<R>(Visitor<R> v) => v.visitStringLiteral(this);
}

/// Nil literals are encoded as this node.
class NilLiteral extends MathExpr {
  NilLiteral(super.token);

  @override
  R accept<R>(Visitor<R> v) => v.visitNilLiteral(this);
}

/// For convenience, table `{key, value}` expressions
/// are encoded as this node.
class KeyValStmt extends Stmt {
  /// Lua table entries have implied keys if none are provided.
  final MathExpr? key;

  /// The value part of the pair.
  final MathExpr value;

  /// Constructs the pair with a given [key].
  KeyValStmt(super.token, {required MathExpr this.key, required this.value});

  /// Constructs the pair without a key.
  /// Lua assigns an integer key in this situation.
  KeyValStmt.autokey(super.token, this.value) : key = null;

  @override
  R accept<R>(Visitor<R> v) => v.visitKeyValStmt(this);
}

/// Table literal expressions `{...}` are encoded by this node.
class TableLiteral extends MathExpr {
  /// Tables may have zero or more [KeyValStmt] pairs.
  final List<KeyValStmt> pairs;
  TableLiteral(super.token, {required this.pairs});

  @override
  R accept<R>(Visitor<R> v) => v.visitTableLiteral(this);
}

/// This abstraction visits every node class variant.
/// Visitors are the staple of this runtime implementation.
/// They can be used to implement semantic checks as well
/// as implement runtimes. Additionally custom visitors c
/// an walk the [AST] of a program and generate lua bytecode.
abstract class Visitor<T> {
  T visitAST(AST ast);
  T visitFuncExpr(FuncExpr expr);
  T visitDeclArg(DeclArg declArg);
  T visitDeclVar(DeclVar declVar);
  T visitDeclMultiVar(DeclMultiVar declMultiVar);
  T visitIfStmt(IfStmt stmt);
  T visitBreakStmt(BreakStmt stmt);
  T visitMemoryAccess(MemoryAccess memoryAccess);
  T visitRawExpr(RawExpr rawExpr);
  T visitSelfExpr(SelfExpr selfExpr);
  T visitAssignStmt(AssignStmt assignStmt);
  T visitAssignMultiStmt(AssignMultiStmt assignMultiStmt);
  T visitGroupExpr(GroupExpr groupExpr);
  T visitNotExpr(NotExpr notExpr);
  T visitBooleanLiteral(BooleanLiteral boolean);
  T visitNumberLiteral(NumberLiteral number);
  T visitStringLiteral(StringLiteral string);
  T visitNilLiteral(NilLiteral nil);
  T visitBinaryExpr(BinaryExpr expr);
  T visitUnaryExpr(UnaryExpr expr);
  T visitReturnStmt(ReturnStmt expr);
  T visitTableLiteral(TableLiteral table);
  T visitKeyValStmt(KeyValStmt keyval);
  T visitDoBlockStmt(DoBlockStmt doBlockStmt);
  T visitWhileLoopStmt(WhileLoopStmt whileLoopStmt);
  T visitForLoopStmt(ForLoopStmt forLoopStmt);
  T visitForIterLoopStmt(ForIterLoopStmt forIterLoopStmt);
  T visitRepeatUntilLoopStmt(RepeatUntilLoopStmt repeatUntilLoopStmt);
  T visitGotoStmt(GotoStmt gotoStmt);
  T visitGotoLabelStmt(GotoLabelStmt gotoLabelStmt);
}
