{#
  Passes when `expression` is true for every row of the model. Returns the rows
  where it is false.

  Used for row-level business rules that not_null, unique and accepted_values
  can't express: a part can't exceed its whole (late orders <= measurable
  orders), a total equals the sum of its parts (GMV = price + freight), a
  validity interval moves forward (valid_to > valid_from). These catch
  aggregation and join mistakes that still give plausible row counts.

  A row where the expression is null passes, as in SQL `where`: test the
  columns for nulls separately when a null is wrong. Same idea as
  dbt_utils.expression_is_true, written out to avoid a package dependency.
#}
{% test expression_is_true(model, expression) %}

select *
from {{ model }}
where not ({{ expression }})

{% endtest %}
