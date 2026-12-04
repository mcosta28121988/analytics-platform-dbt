{% macro latest_version(relation, key) -%}
    {#- Keep the latest version of each key from an append-only raw relation (ADR 0002,
        ADR 0003). Latest = newest business date (_load_date), then the newest load
        (_loaded_at), then the file name as a stable tie-break. -#}
    select *
    from {{ relation }}
    qualify row_number() over (
        partition by {{ key }}
        order by _load_date desc, _loaded_at desc, _source_file desc
    ) = 1
{%- endmacro %}
