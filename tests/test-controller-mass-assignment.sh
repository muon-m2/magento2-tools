#!/usr/bin/env bash
# A controller may not hand the request to a model as a whole. `$entity->setData($post)` lets the request
# write every column of the table, and it drops the columns of a loaded record that the form does not have
# (created_at and the like).
#
# 1. Static: no controller template passes request data to setData() or addData() without a field list.
# 2. The field list of admin-form's Save controller is the field list of its form.xml, without the id.
# 3. Behaviour: run that Save controller against stubs with a POST that carries columns it must not write.
set -uo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/.."
command -v python3 >/dev/null 2>&1 || { echo "skip: python3 not on PATH"; exit 77; }
command -v php >/dev/null 2>&1 || { echo "skip: php not on PATH"; exit 77; }

WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT

FAIL=0
python3 -I - "$WORK/Save.php" <<'PY' || FAIL=1
import glob
import re
import sys

REQUEST = r'(?:getPostValue|getPost|getParams|getParam|getContent|getBodyParams)\('
problems = []


def unsafe(code):
    """setData()/addData() calls that take request data without a fixed field name or a field list."""
    # Only comments that start a line: the redirect path '*/*/' holds both comment marks.
    code = re.sub(r'^\s*(?:/\*.*?\*/|//[^\n]*)', '', code, flags=re.S | re.M)
    tainted = set()

    def dirty(expr):
        if re.search(r'array_intersect_key\(.*::[A-Z_]*FIELDS', expr, re.S):
            return False
        return bool(re.search(REQUEST, expr)) or any(re.search(rf'\${v}\b', expr) for v in tainted)

    for _ in range(5):      # a variable can be copied before it is used
        for var, expr in re.findall(r'\$(\w+)\s*=(?![=>])\s*([^;]+);', code):
            if dirty(expr):
                tainted.add(var)
        for expr, names in re.findall(r'foreach\s*\((.+?)\s+as\s+([^)]+)\)', code):
            if dirty(expr):
                tainted.update(re.findall(r'\$(\w+)', names))
    found = []
    for args in re.findall(r'->(?:setData|addData)\(([^;]*)\);', code):
        if not re.match(r"\s*(?:'[^']*'|self::\w+)\s*,", args) and dirty(args):
            found.append(args.strip())
    return found


# The scan must see the forms it looks for, or a clean result means nothing.
for bad in ("return $r->setPath('*/*/'); $d = $this->getRequest()->getPostValue(); $e->setData($d); $r->setPath('*/*/');",
            '$d = $this->getRequest()->getPostValue(); $e->setData($d);',
            '$e->addData($this->getRequest()->getParams());',
            '$a = $r->getPostValue(); $b = $a; $e->addData($b);',
            '$a = $r->getPostValue(); foreach ($a as $k => $v) { $e->setData($k, $v); }'):
    if not unsafe(bad):
        problems.append(f'the scan misses: {bad}')
for good in ("$d = $r->getPostValue(); $e->setData('name', $d['name']);",
             '$d = $r->getPostValue(); $e->addData(array_intersect_key($d, array_flip(self::EDITABLE_FIELDS)));',
             "$i->setData('status', $this->status);"):
    if unsafe(good):
        problems.append(f'the scan rejects: {good}')

scanned = 0
for path in sorted(glob.glob('skills/*/templates/**/*.php', recursive=True)):
    text = open(path, encoding='utf-8').read()
    if not re.search(r'^namespace [^;]*\\Controller\b', text, re.M):
        continue
    scanned += 1
    problems += [f'{path}: request data goes into setData/addData({a})' for a in unsafe(text)]
if scanned < 8:
    problems.append(f'only {scanned} controller templates scanned, the pattern is wrong')
# Guidance that tells the model to write the same thing.
for path in sorted(glob.glob('skills/**/*.md', recursive=True)):
    for hit in re.findall(r'(?:setData|addData)\(\$(?:post|data|request)\w*\)`? directly', open(path, encoding='utf-8').read()):
        problems.append(f'{path} recommends {hit}')

save = open('skills/admin-form/templates/controller-save.php', encoding='utf-8').read()
form = open('skills/admin-form/templates/form.xml', encoding='utf-8').read()
const = re.search(r'const EDITABLE_FIELDS = \[(.*?)\];', save, re.S)
listed = re.findall(r"'([^']+)'", const.group(1)) if const else []
fields = [f for f in re.findall(r'<field name="([^"]+)"', form) if f != '{entity}_id']
if listed != fields:
    problems.append(f'Save accepts {listed}, form.xml has the fields {fields}')

for token, value in {'{Vendor}': 'Acme', '{Module}': 'Blog', '{Entity}': 'Post', '{entity}': 'post',
                     '{vendor_lower}': 'acme', '{module_lower}': 'blog'}.items():
    save = save.replace(token, value)
open(sys.argv[1], 'w', encoding='utf-8').write(save)
if problems:
    print('FAIL: a controller passes the request to a model without a field list')
    for p in problems:
        print('  ' + p)
    sys.exit(1)
PY

cat > "$WORK/run.php" <<'PHP'
<?php
declare(strict_types=1);

namespace Magento\Framework\App\Action { interface HttpPostActionInterface {} }
namespace Magento\Framework\App\Request { interface DataPersistorInterface {} }
namespace Magento\Framework\Data\Form\FormKey { class Validator { public function validate($r) { return true; } } }
namespace Magento\Framework\Exception {
    class LocalizedException extends \Exception {}
    class NoSuchEntityException extends LocalizedException {}
}
namespace Magento\Framework\Controller\Result {
    class Redirect {
        public string $path = ''; public array $params = [];
        public function setPath($p, $a = []) { $this->path = $p; $this->params = $a; return $this; }
    }
}
namespace Magento\Backend\App\Action { class Context { public function __construct(public $request, public $messages) {} } }
namespace Magento\Backend\App {
    class Action {
        protected $resultRedirectFactory; protected $messageManager; private $request;
        public function __construct($context) {
            $this->request = $context->request; $this->messageManager = $context->messages;
            $this->resultRedirectFactory = new class {
                public function create() { return new \Magento\Framework\Controller\Result\Redirect(); }
            };
        }
        public function getRequest() { return $this->request; }
    }
}
namespace Acme\Blog\Api { interface PostRepositoryInterface {} }
namespace Acme\Blog\Model {
    class Post {
        public function __construct(public array $data = []) {}
        public function setData($k, $v = null) { if (is_array($k)) { $this->data = $k; } else { $this->data[$k] = $v; } return $this; }
        public function addData(array $a) { foreach ($a as $k => $v) { $this->data[$k] = $v; } return $this; }
        public function getId() { return $this->data['post_id'] ?? null; }
    }
    class PostFactory { public function create() { return new Post(); } }
}
namespace {
    function __($t, ...$a) { return $t; }
    require $argv[1];

    $fail = 0;
    $check = static function (bool $ok, string $what) use (&$fail) { if (!$ok) { echo "FAIL: $what\n"; $fail = 1; } };
    $run = static function (array $post, ?\Exception $error = null) {
        $request = new class ($post) {
            public function __construct(private array $post) {}
            public function getPostValue() { return $this->post; }
            public function getParam($k) { return $this->post[$k] ?? null; }
        };
        $messages = new class {
            public array $errors = []; public array $ok = [];
            public function addErrorMessage($m) { $this->errors[] = $m; }
            public function addSuccessMessage($m) { $this->ok[] = $m; }
            public function addExceptionMessage($e, $m) { $this->errors[] = $m; }
        };
        $repo = new class ($error) implements \Acme\Blog\Api\PostRepositoryInterface {
            public ?array $saved = null;
            public function __construct(private ?\Exception $error) {}
            public function getById(int $id) {
                if ($id !== 7) { throw new \Magento\Framework\Exception\NoSuchEntityException('gone'); }
                return new \Acme\Blog\Model\Post(['post_id' => 7, 'title' => 'Old', 'is_active' => '1',
                    'content' => 'Old text', 'created_at' => '2020-01-01', 'author_id' => 3]);
            }
            public function save($e) {
                if ($this->error) { throw $this->error; }
                $this->saved = $e->data;
                if (!$e->getId()) { $e->data['post_id'] = 8; }
                return $e;
            }
        };
        $persistor = new class implements \Magento\Framework\App\Request\DataPersistorInterface {
            public array $set = []; public array $cleared = [];
            public function set($k, $v) { $this->set[$k] = $v; }
            public function clear($k) { $this->cleared[] = $k; }
        };
        $redirect = (new \Acme\Blog\Controller\Adminhtml\Post\Save(
            new \Magento\Backend\App\Action\Context($request, $messages),
            new \Magento\Framework\Data\Form\FormKey\Validator(), $repo, new \Acme\Blog\Model\PostFactory(), $persistor
        ))->execute();
        return [$repo->saved, $redirect, $messages, $persistor];
    };
    $evil = ['created_at' => '1999-01-01', 'author_id' => 99, 'form_key' => 'k'];

    [$saved] = $run(['post_id' => '7', 'title' => 'New', 'is_active' => '0'] + $evil);
    $check(($saved['title'] ?? null) === 'New' && ($saved['is_active'] ?? null) === '0', 'the form fields are not saved');
    $check(($saved['author_id'] ?? null) === 3, 'the request wrote author_id, which the form does not have');
    $check(($saved['created_at'] ?? null) === '2020-01-01', 'created_at of the loaded record is lost or overwritten');
    $check(($saved['content'] ?? null) === 'Old text', 'a field that was not posted lost its value');
    $check(($saved['post_id'] ?? null) === 7, 'the id of the loaded record changed');
    $check(!isset($saved['form_key']), 'the form key went into the model');

    [$saved, $redirect, , $persistor] = $run(['post_id' => '', 'title' => 'First', 'back' => 'edit'] + $evil);
    $check($saved === ['title' => 'First'], 'a new record takes more than the form fields: ' . json_encode($saved));
    $check($redirect->path === '*/*/edit' && $redirect->params['post_id'] === 8, '"back" does not return to the saved record');
    $check($persistor->cleared === ['acme_blog_post'], 'the persistor is not cleared');

    [, $redirect, $messages, $persistor] = $run(['post_id' => '7', 'title' => 'Bad'],
        new \Magento\Framework\Exception\LocalizedException('Title is taken.'));
    $check($messages->errors === ['Title is taken.'], 'the reason of a failed save is not shown');
    $check(($persistor->set['acme_blog_post']['title'] ?? null) === 'Bad', 'the input of a failed save is lost');
    $check($redirect->path === '*/*/edit' && $redirect->params['post_id'] === 7, 'a failed save does not return to the form');

    [$saved, $redirect, $messages] = $run(['post_id' => '55', 'title' => 'X']);
    $check($saved === null && $messages->errors !== [] && $redirect->path === '*/*/', 'an unknown id was saved');
    exit($fail);
}
PHP
php -d display_errors=1 "$WORK/run.php" "$WORK/Save.php" || FAIL=1
[ "$FAIL" = 0 ] && echo "PASS: controllers write only the fields they list"
exit "$FAIL"
