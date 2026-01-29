import 'package:analyzer/dart/analysis/utilities.dart';
import 'package:analyzer/dart/ast/ast.dart';
import 'package:analyzer/dart/ast/visitor.dart';
import 'package:analyzer/source/line_info.dart';

/// Visits AST nodes and collects executable lines
class ExecutableLineVisitor extends RecursiveAstVisitor<void> {
  final String filePath;
  final List<int> executableLines = [];
  final LineInfo lineInfo;

  ExecutableLineVisitor(this.filePath, this.lineInfo);

  @override
  void visitExpressionStatement(ExpressionStatement node) {
    _recordLine(node.offset);
    super.visitExpressionStatement(node);
  }

  @override
  void visitReturnStatement(ReturnStatement node) {
    _recordLine(node.offset);
    super.visitReturnStatement(node);
  }

  @override
  void visitVariableDeclarationStatement(VariableDeclarationStatement node) {
    // Only record variable declarations with initializers
    for (final variable in node.variables.variables) {
      if (variable.initializer != null) {
        _recordLine(node.offset);
        break;
      }
    }
    super.visitVariableDeclarationStatement(node);
  }

  @override
  void visitIfStatement(IfStatement node) {
    // Check if this IfStatement is a direct elseStatement of another IfStatement
    // (i.e., this is an "else if"). If so, don't record its line because we can't
    // insert a hit call between "}" and "else if" - that would be a syntax error.
    // Only insert hit after the entire if-else chain completes.
    final parent = node.parent;
    if (parent is IfStatement && parent.elseStatement == node) {
      // This is an "else if" - skip recording this line
      // The parent if statement's line is already recorded
    } else {
      _recordLine(node.offset);
    }
    super.visitIfStatement(node);
  }

  @override
  void visitForStatement(ForStatement node) {
    _recordLine(node.offset);
    super.visitForStatement(node);
  }

  @override
  void visitForEachPartsWithDeclaration(ForEachPartsWithDeclaration node) {
    _recordLine(node.offset);
    super.visitForEachPartsWithDeclaration(node);
  }

  @override
  void visitWhileStatement(WhileStatement node) {
    _recordLine(node.offset);
    super.visitWhileStatement(node);
  }

  @override
  void visitDoStatement(DoStatement node) {
    _recordLine(node.offset);
    super.visitDoStatement(node);
  }

  @override
  void visitSwitchStatement(SwitchStatement node) {
    _recordLine(node.offset);
    super.visitSwitchStatement(node);
  }

  @override
  void visitSwitchCase(SwitchCase node) {
    _recordLine(node.offset);
    super.visitSwitchCase(node);
  }

  @override
  void visitSwitchDefault(SwitchDefault node) {
    _recordLine(node.offset);
    super.visitSwitchDefault(node);
  }

  @override
  void visitTryStatement(TryStatement node) {
    _recordLine(node.offset);
    super.visitTryStatement(node);
  }

  @override
  void visitCatchClause(CatchClause node) {
    _recordLine(node.offset);
    super.visitCatchClause(node);
  }

  @override
  void visitAssertStatement(AssertStatement node) {
    _recordLine(node.offset);
    super.visitAssertStatement(node);
  }

  @override
  void visitBreakStatement(BreakStatement node) {
    _recordLine(node.offset);
    super.visitBreakStatement(node);
  }

  @override
  void visitContinueStatement(ContinueStatement node) {
    _recordLine(node.offset);
    super.visitContinueStatement(node);
  }

  @override
  void visitThrowExpression(ThrowExpression node) {
    _recordLine(node.offset);
    super.visitThrowExpression(node);
  }

  @override
  void visitRethrowExpression(RethrowExpression node) {
    _recordLine(node.offset);
    super.visitRethrowExpression(node);
  }

  @override
  void visitYieldStatement(YieldStatement node) {
    _recordLine(node.offset);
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

    return ParseResult(
      filePath: filePath,
      executableLines: visitor.executableLines..sort(),
      unit: result.unit,
      lineInfo: result.lineInfo,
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
  final List<int> executableLines;
  final CompilationUnit unit;
  final LineInfo lineInfo;

  ParseResult({
    required this.filePath,
    required this.executableLines,
    required this.unit,
    required this.lineInfo,
  });

  /// Get total line count
  int get totalLines => lineInfo.lineCount;

  /// Get executable line count
  int get executableLineCount => executableLines.length;

  @override
  String toString() =>
      'ParseResult($filePath: $executableLineCount executable lines)';
}
