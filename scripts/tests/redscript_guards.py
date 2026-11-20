"""Read and evaluate bounded scalar Redscript guards with explicit test stubs.

This is not a Redscript interpreter or native engine test. Guard paths contain
lexical enclosing conditions only; preceding returns must be checked separately.
Statements, casts, constructors, division and else branches are unsupported.
"""
import ast
import re


def _mask(source):
    pattern = r'//[^\n]*|/\*.*?\*/|[nt]?"(?:\\.|[^"\\])*"'
    return re.sub(pattern, lambda m: ''.join('\n' if c == '\n' else ' ' for c in m[0]),
                  source, flags=re.DOTALL)


def _close(mask, start):
    depth = 0
    for index in range(start, len(mask)):
        depth += (mask[index] == '{') - (mask[index] == '}')
        if depth == 0:
            return index
    raise ValueError('Unclosed Redscript block')


def function_body(source, name):
    mask = _mask(source)
    matches = list(re.finditer(r'\bfunc\s+' + re.escape(name) + r'\s*\(', mask))
    if len(matches) != 1:
        raise ValueError('Expected one function: ' + name)
    start = mask.index('{', matches[0].end())
    return source[start + 1:_close(mask, start)]


def block_after(source, marker):
    if source.count(marker) != 1:
        raise ValueError('Expected one block marker: ' + marker)
    mask = _mask(source)
    start = mask.index('{', source.index(marker) + len(marker))
    return source[start + 1:_close(mask, start)]


def _if_blocks(source):
    mask = _mask(source)
    if re.search(r'\belse\b', mask):
        raise ValueError('Extract an else-free block before reading guard paths')
    blocks = []
    for match in re.finditer(r'\bif\b', mask):
        start = mask.index('{', match.end())
        blocks.append((source[match.end():start].strip(), start, _close(mask, start)))
    return blocks


def guards_for(source, statement):
    """Return actual enclosing conditions for every exact statement occurrence."""
    mask = _mask(source)
    blocks = _if_blocks(source)
    paths = []
    for match in re.finditer(re.escape(statement), source):
        if not mask[match.start():match.end()].strip():
            continue
        paths.append([condition for condition, start, end in blocks
                      if start < match.start() < end])
    if not paths:
        raise ValueError('Statement not found: ' + statement)
    return paths


def binding_expression(source, name):
    mask = _mask(source)
    pattern = r'\blet\s+' + re.escape(name) + r'(?:\s*:\s*[^=;]+)?\s*=([^;]+);'
    matches = list(re.finditer(pattern, mask))
    if len(matches) != 1:
        raise ValueError('Expected one binding: ' + name)
    return source[matches[0].start(1):matches[0].end(1)].strip()


def evaluate(expression, receiver=None, bindings=None):
    """Evaluate a source guard, using only the state and APIs supplied by tests."""
    tokens = re.findall(r'[nt]?"(?:\\.|[^"\\])*"|&&|\|\||!=|==|<=|>=|!|'
                        r'\b\d+(?:\.\d+)?(?:ul|u|l|f)?\b|\b\w+\b|[^\w\s]', expression)
    converted = []
    for token in tokens:
        if token.startswith(('n"', 't"')):
            token = token[1:]
        elif token in ('&&', '||', '!', 'true', 'false', 'null'):
            token = {'&&':'and', '||':'or', '!':'not', 'true':'True',
                     'false':'False', 'null':'None'}[token]
        elif re.fullmatch(r'\d+(?:\.\d+)?(?:ul|u|l|f)', token):
            token = re.sub(r'(?:ul|u|l|f)$', '', token)
        converted.append(token)
    translated = ' '.join(converted)
    try:
        tree = ast.parse(translated, mode='eval')
    except SyntaxError as error:
        raise ValueError('Unsupported guard syntax: ' + expression) from error
    allowed = (ast.Expression, ast.BoolOp, ast.BinOp, ast.UnaryOp, ast.Compare,
               ast.Call, ast.Attribute, ast.Name, ast.Load, ast.Constant, ast.Subscript, ast.List,
               ast.And, ast.Or, ast.Not, ast.Add, ast.Sub, ast.Mult, ast.Div,
               ast.Mod, ast.USub, ast.UAdd, ast.Eq, ast.NotEq, ast.Lt, ast.LtE,
               ast.Gt, ast.GtE)
    if any(not isinstance(node, allowed) for node in ast.walk(tree)):
        raise ValueError('Unsupported guard syntax: ' + expression)
    namespace = {'this':receiver, 'Equals':lambda a,b:a == b,
                 'NotEquals':lambda a,b:a != b, 'IsDefined':lambda value:value is not None}
    namespace.update(bindings or {})
    return eval(compile(tree, '<Redscript guard>', 'eval'), {'__builtins__':{}}, namespace)
