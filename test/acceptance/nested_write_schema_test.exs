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

  defmodule Item do
    use Ash.TypedStruct

    typed_struct do
      field(:label, Label)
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
      default_accept([:payload])
      defaults([:read, :create])
    end

    attributes do
      uuid_primary_key(:id)
      attribute(:payload, Payload, public?: true, allow_nil?: false)
    end
  end

  defmodule Domain do
    use Ash.Domain, extensions: [AshJsonApi.Domain]

    resources do
      resource Order
    end
  end

  test "write validation follows new types, tagged unions and arrays without relaxing reads" do
    [route] = AshJsonApi.JsonSchema.generate([Domain])["links"]
    validator = JsonXema.new(route["schema"])

    validate = fn item ->
      payload = %{"kind" => "batch", "items" => [item]}

      JsonXema.validate(validator, %{
        "data" => %{"type" => "order", "attributes" => %{"payload" => payload}}
      })
    end

    assert :ok = validate.(%{"label" => "alias"})
    assert :ok = validate.(%{"label" => nil})
    assert :ok = validate.(%{})
    assert {:error, _} = validate.(%{"label" => "typo"})
    assert {:error, _} = validate.(%{"quantity" => nil})

    schema = AshJsonApi.JsonSchema.attribute_schema(Ash.Resource.Info.attribute(Order, :payload))
    [batch] = schema["oneOf"]
    assert batch["properties"]["items"]["items"]["properties"]["label"]["enum"] == ["stored"]
  end
end
