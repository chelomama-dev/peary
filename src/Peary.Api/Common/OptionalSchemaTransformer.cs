using Microsoft.AspNetCore.OpenApi;
using Microsoft.OpenApi;
using Peary.Application.Common;

namespace Peary.Api.Common;

/// <summary>
/// Describes a PATCH field (<see cref="Optional{T}"/>) as its value, which is what goes on the wire, and as not
/// required: it can be left out.
/// </summary>
internal sealed class OptionalSchemaTransformer : IOpenApiSchemaTransformer
{
    public async Task TransformAsync(
        OpenApiSchema schema, OpenApiSchemaTransformerContext context, CancellationToken cancellationToken)
    {
        if (ValueTypeOf(context.JsonTypeInfo.Type) is { } valueType)
        {
            var value = await context.GetOrCreateSchemaAsync(valueType, null, cancellationToken);
            // Sending null clears a nullable field
            schema.Type = value.Type | JsonSchemaType.Null;
            schema.Format = value.Format;
            schema.Properties = null;
            schema.Required = null;
            return;
        }

        if (schema.Required is { Count: > 0 } required)
        {
            foreach (var property in context.JsonTypeInfo.Properties)
            {
                if (ValueTypeOf(property.PropertyType) is not null)
                {
                    required.Remove(property.Name);
                }
            }
        }
    }

    private static Type? ValueTypeOf(Type type) =>
        type.IsGenericType && type.GetGenericTypeDefinition() == typeof(Optional<>)
            ? type.GetGenericArguments()[0]
            : null;
}
