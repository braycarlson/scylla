# Django Templates

This page describes how the HTML of a Django template is validated.

A template can render different HTML, depending on its conditions. An error is reported if a combination of the conditions renders invalid HTML:

```html
{% if a %}<div>{% endif %}
<p>Hello</p>
{% if b %}</div>{% endif %}
```

This template is reported, because `a` can be true while `b` is false. The same template is valid if both conditions are `a`. Combined conditions such as `{% if a and b %}` and comparisons such as `{% if s == "x" %}` are also supported.

## Loops

A loop is checked for zero, one and several iterations. The values of `forloop.first` and `forloop.last` are supported.

Some conditions cannot be evaluated statically, such as `forloop.counter|divisibleby:3`. An error that only depends on one of these conditions is not reported.

If a loop is nested inside five or more loops, its intermediate iterations are not checked.

## Blocks

The parent template is not resolved when a child template is checked. For this reason, the content of a `{% block %}` is only checked from the first tag or comment. A block that contains JavaScript is not reported. The same applies to a `{% partialdef %}` that is not inline.

## Limits

If a template has too many combinations of conditions, the checker returns `DepthExceeded`. It also returns the errors that do not depend on a combination.
