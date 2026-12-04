{% macro non_sales_order_statuses() -%}
    {#- The non_sales_order_statuses var as a quoted SQL list, e.g.
        'canceled', 'unavailable'. Use as: order_status in (...). -#}
    {%- for status in var('non_sales_order_statuses') -%}
        '{{ status }}'{{ ', ' if not loop.last }}
    {%- endfor -%}
{%- endmacro %}
