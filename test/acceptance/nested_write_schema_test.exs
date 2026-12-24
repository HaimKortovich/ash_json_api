# SPDX-FileCopyrightText: 2019 ash_json_api contributors <https://github.com/ash-project/ash_json_api/graphs/contributors>
#
# SPDX-License-Identifier: MIT

defmodule Test.Acceptance.NestedWriteSchemaTest do
  use ExUnit.Case, async: true

  defmodule Label do
    use Ash.Type.NewType, subtype_of: :string
    use AshJsonApi.Type

    @impl true
    def json_schema(_), do: %{"type" => "string", "enum" => ["stored"]}

    @impl true
    def json_write_schema(_), do: %{"type" => "string", "enum" => ["stored", "alias"]}
  end

  defmodule ShortLabel do
    use Ash.Type.NewType, subtype_of: Label
  end

  defmodule Item do
    use Ash.TypedStruct

    typed_struct do
      field(:label, Label)
      field(:short_label, ShortLabel)
      field(:quantity, :integer, allow_nil?: false, default: 1)
    end
  end

  defmodule Batch do
    use Ash.TypedStruct

    typed_struct do
      field(:kind, :string, allow_nil?: false)
      field(:items, {:array, Item}, allow_nil?: false)
    end
  end

  defmodule Payload do
    use Ash.Type.NewType,
      subtype_of: :union,
      constraints: [types: [batch: [type: Batch, tag: :kind, tag_value: "batch"]]]
  end

  defmodule Order do
    use Ash.Resource,
      domain: Test.Acceptance.NestedWriteSchemaTest.Domain,
      data_layer: Ash.DataLayer.Ets,
      extensions: [AshJsonApi.Resource]

    json_api do
      type "order"

      routes do
        base "/orders"
        post :create
      end
    end

    actions do
      default_accept([:payload, :submitted_at])
      defaults([:read, :create])
    end

    attributes do
      uuid_primary_key(:id)
      attribute(:payload, Payload, public?: true, allow_nil?: false)
      attribute(:submitted_at, :utc_datetime_usec, public?: true)
    end
  end

  defmodule Domain do
    use Ash.Domain, extensions: [AshJsonApi.Domain]

    resources do
      resource Order
    end
  end

  defp validator do
    [route] = AshJsonApi.JsonSchema.generate([Domain])["links"]
    JsonXema.new(route["schema"])
  end

  defp validate(item, extra \\ %{}) do
    payload = %{"kind" => "batch", "items" => [item]}
    attributes = Map.put(extra, "payload", payload)

    JsonXema.validate(validator(), %{
      "data" => %{"type" => "order", "attributes" => attributes}
    })
  end

  test "primitive constraints take priority over the underlying new type" do
    assert :ok = validate(%{}, %{"submitted_at" => "2026-01-01T00:00:00Z"})
    assert {:error, _} = validate(%{}, %{"submitted_at" => 42})
  end

  test "a wrapper keeps the intermediate type's write callback" do
    assert :ok = validate(%{"short_label" => "alias"})
    assert {:error, _} = validate(%{"short_label" => "typo"})
  end

  test "write validation follows new types, tagged unions and arrays without relaxing reads" do
    assert :ok = validate(%{"label" => "alias"})
    assert :ok = validate(%{"label" => nil})
    assert :ok = validate(%{})
    assert {:error, _} = validate(%{"label" => "typo"})
    assert {:error, _} = validate(%{"quantity" => nil})

    schema = AshJsonApi.JsonSchema.attribute_schema(Ash.Resource.Info.attribute(Order, :payload))
    [batch] = schema["oneOf"]
    assert batch["properties"]["items"]["items"]["properties"]["label"]["enum"] == ["stored"]
  end
end
