{#
  Passes when every non-null value of `column_name` is between `min_value` and
  `max_value` (inclusive). Either bound can be left out: a missing bound is
  replaced by the column itself, and `x < x` is never true.

  Used for the odd-but-real values found in Phase 0 (D10: zero payments, zero
  instalments, 0 g products, a 2020 shipping limit). Those tests run with
  severity: warn, so they report the rows without failing the build: the values
  are documented, not corrected. Same idea as dbt_utils.accepted_range, written
  out to avoid a package dependency.
#}
{% test accepted_range(model, column_name, min_value=none, max_value=none) %}

select {{ column_name }}
from {{ model }}
where
    {{ column_name }} < {{ column_name if min_value is none else min_value }}
    or {{ column_name }} > {{ column_name if max_value is none else max_value }}

{% endtest %}
