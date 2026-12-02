{#
  Passes when the combination of `combination_of_columns` is unique in the model.

  Why a custom test: order_reviews is unique on (review_id, order_id), not review_id
  alone (Phase 0, D1). dbt's built-in `unique` test takes one column. This is the
  same idea as dbt_utils.unique_combination_of_columns, written out so the project
  doesn't take a package dependency for one test (ADR policy: packages only with a
  clear use case).
#}
{% test unique_combination_of_columns(model, combination_of_columns) %}

select
    {{ combination_of_columns | join(', ') }},
    count(*) as n_rows
from {{ model }}
group by {{ combination_of_columns | join(', ') }}
having count(*) > 1

{% endtest %}
