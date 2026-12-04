{% macro price_band(price_column) -%}
    {#- Price band label for an average price (metrics.md), from the
        price_band_edges var: 'under 50', '50-100', ..., '500 and over'.
        A null price (no sales) is 'no sales'. -#}
    {%- set edges = var('price_band_edges') -%}
    case
        when {{ price_column }} is null then 'no sales'
        {%- for edge in edges %}
        when {{ price_column }} < {{ edge }} then '
            {{- 'under ' ~ edge if loop.first else edges[loop.index0 - 1] ~ '-' ~ edge -}}
        '
        {%- endfor %}
        else '{{ edges[-1] }} and over'
    end
{%- endmacro %}

{% macro price_band_sort(price_column) -%}
    {#- Sort order for price_band: 0 = no sales, 1 = lowest band, and so on,
        so Power BI can sort the band labels by price, not alphabetically. -#}
    {%- set edges = var('price_band_edges') -%}
    case
        when {{ price_column }} is null then 0
        {%- for edge in edges %}
        when {{ price_column }} < {{ edge }} then {{ loop.index }}
        {%- endfor %}
        else {{ edges | length + 1 }}
    end
{%- endmacro %}
