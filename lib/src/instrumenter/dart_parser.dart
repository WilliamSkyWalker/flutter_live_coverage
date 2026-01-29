import 'package:analyzer/dart/analysis/utilities.dart';
import 'package:analyzer/dart/ast/ast.dart';
import 'package:analyzer/dart/ast/visitor.dart';
import 'package:analyzer/source/line_info.dart';

/// Visits AST nodes and collects executable lines
class ExecutableLineVisitor extends RecursiveAstVisitor<void> {
  final String filePath;
  final List<int> executableLines = [];
  final LineInfo lineInfo;
  final CompilationUnit unit;

  ExecutableLineVisitor(this.filePath, this.lineInfo, this.unit);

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

    // Check what contains the start of this line
    final containerNode = _findDeepestNodeContaining(lineStart);
    if (containerNode == null) return false;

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

  AstNode? _findDeepestNodeContaining(int offset) {
    AstNode? result;

    void visit(AstNode node) {
      if (node.offset <= offset && node.end > offset) {
        result = node;
        for (final child in node.childEntities) {
          if (child is AstNode) {
            visit(child);
          }
        }
      }
    }

    visit(unit);
    return result;
  }

  @override
  void visitExpressionStatement(ExpressionStatement node) {
    if (!_isInInvalidContext(node) && !_isOnSharedLine(node) && !_isInBracelessControlFlow(node)) {
      _recordLine(node.offset);
    }
    super.visitExpressionStatement(node);
  }

  @override
  void visitReturnStatement(ReturnStatement node) {
    if (!_isInInvalidContext(node) && !_isMultiLineConstructorReturn(node) && !_isInBracelessControlFlow(node)) {
      _recordLine(node.offset);
    }
    super.visitReturnStatement(node);
  }

  @override
  void visitVariableDeclarationStatement(VariableDeclarationStatement node) {
    if (_isInInvalidContext(node) || _isInBracelessControlFlow(node)) {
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

  @override
  void visitIfStatement(IfStatement node) {
    if (_isInInvalidContext(node)) {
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
    if (!_isInInvalidContext(node)) {
      _recordLine(node.offset);
    }
    super.visitForStatement(node);
  }

  @override
  void visitForEachPartsWithDeclaration(ForEachPartsWithDeclaration node) {
    if (!_isInInvalidContext(node)) {
      _recordLine(node.offset);
    }
    super.visitForEachPartsWithDeclaration(node);
  }

  @override
  void visitWhileStatement(WhileStatement node) {
    if (!_isInInvalidContext(node)) {
      _recordLine(node.offset);
    }
    super.visitWhileStatement(node);
  }

  @override
  void visitDoStatement(DoStatement node) {
    if (!_isInInvalidContext(node)) {
      _recordLine(node.offset);
    }
    super.visitDoStatement(node);
  }

  @override
  void visitSwitchStatement(SwitchStatement node) {
    if (!_isInInvalidContext(node)) {
      _recordLine(node.offset);
    }
    super.visitSwitchStatement(node);
  }

  @override
  void visitSwitchCase(SwitchCase node) {
    if (!_isInInvalidContext(node)) {
      _recordLine(node.offset);
    }
    super.visitSwitchCase(node);
  }

  @override
  void visitSwitchDefault(SwitchDefault node) {
    if (!_isInInvalidContext(node)) {
      _recordLine(node.offset);
    }
    super.visitSwitchDefault(node);
  }

  @override
  void visitTryStatement(TryStatement node) {
    if (!_isInInvalidContext(node)) {
      _recordLine(node.offset);
    }
    super.visitTryStatement(node);
  }

  @override
  void visitCatchClause(CatchClause node) {
    if (!_isInInvalidContext(node)) {
      _recordLine(node.offset);
    }
    super.visitCatchClause(node);
  }

  @override
  void visitAssertStatement(AssertStatement node) {
    if (!_isInInvalidContext(node)) {
      _recordLine(node.offset);
    }
    super.visitAssertStatement(node);
  }

  @override
  void visitBreakStatement(BreakStatement node) {
    if (!_isInInvalidContext(node)) {
      _recordLine(node.offset);
    }
    super.visitBreakStatement(node);
  }

  @override
  void visitContinueStatement(ContinueStatement node) {
    if (!_isInInvalidContext(node)) {
      _recordLine(node.offset);
    }
    super.visitContinueStatement(node);
  }

  @override
  void visitThrowExpression(ThrowExpression node) {
    // ThrowExpression can appear in various contexts, only record if in statement context
    if (!_isInInvalidContext(node)) {
      // Check if it's a direct child of an ExpressionStatement
      if (node.parent is ExpressionStatement) {
        // Already handled by visitExpressionStatement
        super.visitThrowExpression(node);
        return;
      }
    }
    super.visitThrowExpression(node);
  }

  @override
  void visitRethrowExpression(RethrowExpression node) {
    if (!_isInInvalidContext(node)) {
      if (node.parent is ExpressionStatement) {
        super.visitRethrowExpression(node);
        return;
      }
    }
    super.visitRethrowExpression(node);
  }

  @override
  void visitYieldStatement(YieldStatement node) {
    if (!_isInInvalidContext(node)) {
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

    final visitor = ExecutableLineVisitor(filePath, result.lineInfo, result.unit);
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
  final List<int> executableLines;
  final CompilationUnit unit;
  final LineInfo lineInfo;
  final bool isPartFile;
  final int? libraryDirectiveLine;
  final int? lastImportLine;

  ParseResult({
    required this.filePath,
    required this.executableLines,
    required this.unit,
    required this.lineInfo,
    this.isPartFile = false,
    this.libraryDirectiveLine,
    this.lastImportLine,
  });

  /// Get total line count
  int get totalLines => lineInfo.lineCount;

  /// Get executable line count
  int get executableLineCount => executableLines.length;

  @override
  String toString() =>
      'ParseResult($filePath: $executableLineCount executable lines, isPartFile: $isPartFile)';
}
