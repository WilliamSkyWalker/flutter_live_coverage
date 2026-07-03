import 'package:analyzer/dart/analysis/utilities.dart';
import 'package:analyzer/dart/ast/ast.dart';
import 'package:analyzer/dart/ast/visitor.dart';
import 'package:analyzer/source/line_info.dart';

/// Placeholder replaced with the actual file ID when inline edits are applied
const String fileIdPlaceholder = '%%COVERAGE_FILE_ID%%';

/// A newline-free text edit at a source offset, used to instrument constructs
/// that cannot take a whole inserted line (catch clauses, `=>` bodies,
/// braceless control-flow bodies). Because the text contains no newline,
/// original line numbers stay valid.
class InlineEdit {
  /// Replace range [start, end) with [text]; start == end is a pure insertion
  final int start;
  final int end;

  /// Text to insert; may contain [fileIdPlaceholder]
  final String text;

  /// Orders edits at the same offset: opening edits carry the construct's
  /// start offset, closing edits its negation, so at a shared offset closers
  /// come first and inner closers precede outer ones
  final int tiebreak;

  /// Line recorded by the hit call embedded in [text], if any
  final int? hitLine;

  InlineEdit({
    required this.start,
    required this.end,
    required this.text,
    required this.tiebreak,
    this.hitLine,
  }) : assert(!text.contains('\n'));

  InlineEdit.insert(int offset, String text, {required int tiebreak, int? hitLine})
      : this(start: offset, end: offset, text: text, tiebreak: tiebreak, hitLine: hitLine);
}

/// Visits AST nodes and collects executable lines
class ExecutableLineVisitor extends RecursiveAstVisitor<void> {
  final String filePath;
  final List<int> executableLines = [];
  final List<InlineEdit> inlineEdits = [];
  final LineInfo lineInfo;

  ExecutableLineVisitor(this.filePath, this.lineInfo);

  String _hitCall(int line) =>
      "CoverageCollector.hit('$fileIdPlaceholder', $line);";

  int _lineOf(int offset) => lineInfo.getLocation(offset).lineNumber;

  /// Common check applied to every statement: the instrumenter inserts a full
  /// line before the statement, which is only safe in a real statement context
  /// and never as the braceless body of a control-flow statement.
  bool _shouldRecord(AstNode node) {
    return !_isInInvalidContext(node) && !_isInBracelessControlFlow(node);
  }

  /// Check if the node is inside a context where we cannot insert statements
  /// (e.g., inside a list literal, argument list, or collection element)
  bool _isInInvalidContext(AstNode node) {
    AstNode? current = node.parent;
    while (current != null) {
      // Cannot insert statements inside list/set/map literals
      if (current is ListLiteral ||
          current is SetOrMapLiteral ||
          current is ArgumentList ||
          current is CollectionElement ||
          current is MapLiteralEntry ||
          current is NamedExpression ||
          current is InterpolationExpression) {
        return true;
      }
      // Stop at block level - we're in a valid statement context
      if (current is Block ||
          current is SwitchMember ||
          current is FunctionBody) {
        return false;
      }
      current = current.parent;
    }
    return false;
  }

  /// Check if the statement is a return statement that returns a constructor call
  /// spanning multiple lines - we cannot insert hit before such statements safely
  bool _isMultiLineConstructorReturn(AstNode node) {
    if (node is ReturnStatement) {
      final expr = node.expression;
      if (expr is InstanceCreationExpression ||
          expr is MethodInvocation ||
          expr is FunctionExpressionInvocation) {
        // Check if the expression spans multiple lines
        final startLine = lineInfo.getLocation(node.offset).lineNumber;
        final endLine = lineInfo.getLocation(node.end).lineNumber;
        if (endLine > startLine) {
          // Multi-line - check if there are arguments that would cause issues
          ArgumentList? args;
          if (expr is InstanceCreationExpression) {
            args = expr.argumentList;
          } else if (expr is MethodInvocation) {
            args = expr.argumentList;
          } else if (expr is FunctionExpressionInvocation) {
            args = expr.argumentList;
          }
          if (args != null && args.arguments.isNotEmpty) {
            // Has arguments spanning multiple lines - safer to skip
            return true;
          }
        }
      }
    }
    return false;
  }

  /// Check if an expression statement is on a line that's part of a larger construct
  /// like an argument in a function call
  bool _isOnSharedLine(AstNode node) {
    final nodeLine = lineInfo.getLocation(node.offset).lineNumber;
    final lineStart = lineInfo.getOffsetOfLine(nodeLine - 1);

    // Find the deepest node containing the start of the line: climb to the
    // nearest ancestor covering that offset, then descend along the single
    // containing path (avoids re-walking the whole unit per statement).
    AstNode scope = node;
    while (scope.offset > lineStart && scope.parent != null) {
      scope = scope.parent!;
    }
    AstNode containerNode = scope;
    bool descended = true;
    while (descended) {
      descended = false;
      for (final child in containerNode.childEntities) {
        if (child is AstNode && child.offset <= lineStart && child.end > lineStart) {
          containerNode = child;
          descended = true;
          break;
        }
      }
    }

    // Walk up from the container to see if we're inside an argument list
    AstNode? current = containerNode;
    while (current != null) {
      if (current is ArgumentList || current is ListLiteral || current is SetOrMapLiteral) {
        // The start of the line is inside an argument list or collection
        // So we shouldn't insert before this line
        return true;
      }
      if (current is Block || current is CompilationUnit) {
        break;
      }
      current = current.parent;
    }
    return false;
  }

  /// Check if the statement is inside a braceless control flow statement
  /// (e.g., if (x) return; - without braces)
  /// Inserting before such statements would break the control flow
  bool _isInBracelessControlFlow(AstNode node) {
    final parent = node.parent;

    // Check if this is the then/else branch of an if without braces
    if (parent is IfStatement) {
      if (parent.thenStatement == node && node is! Block) {
        return true;
      }
      if (parent.elseStatement == node && node is! Block && node is! IfStatement) {
        return true;
      }
    }

    // Check if this is the body of a for/while/do without braces
    if (parent is ForStatement && parent.body == node && node is! Block) {
      return true;
    }
    if (parent is WhileStatement && parent.body == node && node is! Block) {
      return true;
    }
    if (parent is DoStatement && parent.body == node && node is! Block) {
      return true;
    }

    return false;
  }

  @override
  void visitExpressionStatement(ExpressionStatement node) {
    if (_shouldRecord(node) && !_isOnSharedLine(node)) {
      _recordLine(node.offset);
    }
    super.visitExpressionStatement(node);
  }

  @override
  void visitReturnStatement(ReturnStatement node) {
    if (_shouldRecord(node) && !_isMultiLineConstructorReturn(node)) {
      _recordLine(node.offset);
    }
    super.visitReturnStatement(node);
  }

  @override
  void visitVariableDeclarationStatement(VariableDeclarationStatement node) {
    if (!_shouldRecord(node)) {
      super.visitVariableDeclarationStatement(node);
      return;
    }
    // Only record variable declarations with initializers
    for (final variable in node.variables.variables) {
      if (variable.initializer != null) {
        _recordLine(node.offset);
        break;
      }
    }
    super.visitVariableDeclarationStatement(node);
  }

  /// Wrap a braceless control-flow body in braces with a hit call, via inline
  /// (newline-free) edits: `if (c)\n  foo();` -> `if (c)\n  { hit(); foo(); }`.
  /// Line-based insertion before such a body would become the body itself and
  /// change program semantics; wrapping preserves them exactly.
  void _wrapBracelessBody(Statement body) {
    final line = _lineOf(body.offset);
    inlineEdits.add(InlineEdit.insert(
      body.offset,
      '{ ${_hitCall(line)} ',
      tiebreak: body.offset,
      hitLine: line,
    ));
    inlineEdits.add(InlineEdit.insert(
      body.end,
      ' }',
      tiebreak: -body.offset,
    ));
  }

  @override
  void visitIfStatement(IfStatement node) {
    final thenStatement = node.thenStatement;
    if (thenStatement is! Block) {
      _wrapBracelessBody(thenStatement);
    }
    final elseStatement = node.elseStatement;
    if (elseStatement != null &&
        elseStatement is! Block &&
        elseStatement is! IfStatement) {
      _wrapBracelessBody(elseStatement);
    }

    if (!_shouldRecord(node)) {
      super.visitIfStatement(node);
      return;
    }
    // Check if this IfStatement is a direct elseStatement of another IfStatement
    // (i.e., this is an "else if"). If so, don't record its line because we can't
    // insert a hit call between "}" and "else if" - that would be a syntax error.
    final parent = node.parent;
    if (parent is IfStatement && parent.elseStatement == node) {
      // This is an "else if" - skip recording this line
    } else {
      _recordLine(node.offset);
    }
    super.visitIfStatement(node);
  }

  @override
  void visitForStatement(ForStatement node) {
    if (node.body is! Block) {
      _wrapBracelessBody(node.body);
    }
    if (_shouldRecord(node)) {
      _recordLine(node.offset);
    }
    super.visitForStatement(node);
  }

  @override
  void visitWhileStatement(WhileStatement node) {
    if (node.body is! Block) {
      _wrapBracelessBody(node.body);
    }
    if (_shouldRecord(node)) {
      _recordLine(node.offset);
    }
    super.visitWhileStatement(node);
  }

  @override
  void visitDoStatement(DoStatement node) {
    if (node.body is! Block) {
      _wrapBracelessBody(node.body);
    }
    if (_shouldRecord(node)) {
      _recordLine(node.offset);
    }
    super.visitDoStatement(node);
  }

  @override
  void visitSwitchStatement(SwitchStatement node) {
    if (_shouldRecord(node)) {
      _recordLine(node.offset);
    }
    super.visitSwitchStatement(node);
  }

  // NOTE: switch member labels (case/default) are intentionally NOT recorded.
  // Inserting a hit call before "case X:" / "default:" is a syntax error
  // (before the first member) or dead code (after a break), and appending one
  // after the colon would break empty fall-through cases. The statements
  // inside case bodies are recorded individually instead.

  @override
  void visitCatchClause(CatchClause node) {
    // Inject the hit as the first statement INSIDE the catch block so the
    // clause line is only marked covered when an exception is actually caught
    // (a line inserted before "} catch (e) {" would land inside the try block)
    final line = _lineOf(node.offset);
    inlineEdits.add(InlineEdit.insert(
      node.body.leftBracket.end,
      ' ${_hitCall(line)}',
      tiebreak: node.offset,
      hitLine: line,
    ));
    super.visitCatchClause(node);
  }

  /// Instrument an expression function body: `=> e` becomes
  /// `{ hit(); return (e); }` (or `{ hit(); (e); }` when the enclosing
  /// function is syntactically void, where a `return` of a value would not
  /// compile). All edits are inline, so line numbers are preserved even for
  /// multi-line expressions.
  @override
  void visitExpressionFunctionBody(ExpressionFunctionBody node) {
    final useReturn = _expressionBodyForm(node);
    if (useReturn == null) {
      super.visitExpressionFunctionBody(node);
      return;
    }

    final arrow = node.functionDefinition;
    final expression = node.expression;
    final line = _lineOf(expression.offset);

    // The expression is parenthesized so that expressions starting with '{'
    // (e.g. map literals) cannot be parsed as a block in statement form
    inlineEdits.add(InlineEdit(
      start: arrow.offset,
      end: arrow.end,
      text: useReturn ? '{ ${_hitCall(line)} return (' : '{ ${_hitCall(line)} (',
      tiebreak: arrow.offset,
      hitLine: line,
    ));

    final semicolon = node.semicolon;
    if (semicolon != null) {
      inlineEdits.add(
          InlineEdit.insert(expression.end, ')', tiebreak: -arrow.offset));
      inlineEdits.add(
          InlineEdit.insert(semicolon.end, ' }', tiebreak: -arrow.offset));
    } else {
      // Lambda without trailing semicolon (e.g. as an argument)
      inlineEdits.add(
          InlineEdit.insert(expression.end, '); }', tiebreak: -arrow.offset));
    }
    super.visitExpressionFunctionBody(node);
  }

  /// Decide how to rewrite an expression body:
  /// - true: `{ hit(); return (e); }`
  /// - false: `{ hit(); (e); }` (syntactically void functions and setters,
  ///   where returning a value would be a compile error)
  /// - null: skip (named functions/methods without a written return type -
  ///   an override may inherit `void`, which we cannot see without resolution)
  bool? _expressionBodyForm(ExpressionFunctionBody node) {
    final parent = node.parent;
    if (parent is MethodDeclaration) {
      if (parent.isSetter || _isVoidType(parent.returnType)) return false;
      if (parent.returnType == null) return null;
      return true;
    }
    if (parent is FunctionExpression) {
      final declaration = parent.parent;
      if (declaration is FunctionDeclaration) {
        if (declaration.isSetter || _isVoidType(declaration.returnType)) {
          return false;
        }
        if (declaration.returnType == null) return null;
        return true;
      }
      // Bare lambda: `=> e` is spec-equivalent to `{ return e; }` because the
      // closure's return type is inferred from its body
      return true;
    }
    if (parent is ConstructorDeclaration) {
      // Only factory constructors can have expression bodies
      return true;
    }
    return null;
  }

  bool _isVoidType(TypeAnnotation? type) => type?.toSource() == 'void';

  @override
  void visitTryStatement(TryStatement node) {
    if (_shouldRecord(node)) {
      _recordLine(node.offset);
    }
    super.visitTryStatement(node);
  }

  @override
  void visitAssertStatement(AssertStatement node) {
    if (_shouldRecord(node)) {
      _recordLine(node.offset);
    }
    super.visitAssertStatement(node);
  }

  @override
  void visitBreakStatement(BreakStatement node) {
    if (_shouldRecord(node)) {
      _recordLine(node.offset);
    }
    super.visitBreakStatement(node);
  }

  @override
  void visitContinueStatement(ContinueStatement node) {
    if (_shouldRecord(node)) {
      _recordLine(node.offset);
    }
    super.visitContinueStatement(node);
  }

  @override
  void visitYieldStatement(YieldStatement node) {
    if (_shouldRecord(node)) {
      _recordLine(node.offset);
    }
    super.visitYieldStatement(node);
  }

  void _recordLine(int offset) {
    final location = lineInfo.getLocation(offset);
    final line = location.lineNumber;
    if (!executableLines.contains(line)) {
      executableLines.add(line);
    }
  }
}

/// Dart file parser
class DartFileParser {
  /// Parse Dart file and return executable line numbers
  static ParseResult parseFile(String filePath, String content) {
    final result = parseString(
      content: content,
      throwIfDiagnostics: false,
    );

    final visitor = ExecutableLineVisitor(filePath, result.lineInfo);
    result.unit.accept(visitor);

    // Check if this is a part file
    bool isPartFile = false;
    int? libraryDirectiveLine;
    int? lastImportLine;

    for (final directive in result.unit.directives) {
      if (directive is PartOfDirective) {
        isPartFile = true;
        break;
      }
      if (directive is LibraryDirective) {
        libraryDirectiveLine = result.lineInfo.getLocation(directive.offset).lineNumber;
      }
      if (directive is ImportDirective) {
        // Track the END line of the import (for multi-line imports)
        lastImportLine = result.lineInfo.getLocation(directive.end).lineNumber;
      }
    }

    return ParseResult(
      filePath: filePath,
      executableLines: visitor.executableLines..sort(),
      inlineEdits: visitor.inlineEdits,
      unit: result.unit,
      lineInfo: result.lineInfo,
      isPartFile: isPartFile,
      libraryDirectiveLine: libraryDirectiveLine,
      lastImportLine: lastImportLine,
    );
  }

  /// Check if content is valid Dart code
  static bool isValidDart(String content) {
    try {
      final result = parseString(
        content: content,
        throwIfDiagnostics: false,
      );
      // Check for fatal errors
      return !result.errors.any((e) => e.diagnosticCode.severity.ordinal > 1);
    } catch (_) {
      return false;
    }
  }
}

/// Parse result
class ParseResult {
  final String filePath;

  /// Lines instrumented by inserting a hit line before them
  final List<int> executableLines;

  /// Inline (newline-free) edits for constructs that cannot take an inserted
  /// line: catch clauses, `=>` bodies, braceless control-flow bodies
  final List<InlineEdit> inlineEdits;

  final CompilationUnit unit;
  final LineInfo lineInfo;
  final bool isPartFile;
  final int? libraryDirectiveLine;
  final int? lastImportLine;

  ParseResult({
    required this.filePath,
    required this.executableLines,
    this.inlineEdits = const [],
    required this.unit,
    required this.lineInfo,
    this.isPartFile = false,
    this.libraryDirectiveLine,
    this.lastImportLine,
  });

  /// All lines that carry a hit call (line-based plus inline), for the source map
  List<int> get allCoveredLines {
    final lines = <int>{...executableLines};
    for (final edit in inlineEdits) {
      final hitLine = edit.hitLine;
      if (hitLine != null) lines.add(hitLine);
    }
    return lines.toList()..sort();
  }

  /// Copy that instruments nothing (used to inject only the coverage import
  /// into library files whose part files are instrumented)
  ParseResult importOnly() => ParseResult(
        filePath: filePath,
        executableLines: const [],
        inlineEdits: const [],
        unit: unit,
        lineInfo: lineInfo,
        isPartFile: isPartFile,
        libraryDirectiveLine: libraryDirectiveLine,
        lastImportLine: lastImportLine,
      );

  /// Get total line count
  int get totalLines => lineInfo.lineCount;

  /// Get executable line count
  int get executableLineCount => executableLines.length;

  @override
  String toString() =>
      'ParseResult($filePath: $executableLineCount executable lines, '
      '${inlineEdits.length} inline edits, isPartFile: $isPartFile)';
}
