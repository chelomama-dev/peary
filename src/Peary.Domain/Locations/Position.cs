namespace Peary.Domain.Locations;

/// <summary>A fix as the phone reports it: WGS84 degrees and the radius of its accuracy in metres.</summary>
public readonly record struct Position
{
    public const double MaxAccuracy = 100_000;

    /// <exception cref="ArgumentOutOfRangeException">A value is out of range, or not a number.</exception>
    public Position(double latitude, double longitude, double accuracy)
    {
        // The negated comparisons also refuse NaN
        if (!(latitude is >= -90 and <= 90))
        {
            throw new ArgumentOutOfRangeException(nameof(latitude), latitude, "Latitude is -90 to 90.");
        }

        if (!(longitude is >= -180 and <= 180))
        {
            throw new ArgumentOutOfRangeException(nameof(longitude), longitude, "Longitude is -180 to 180.");
        }

        if (!(accuracy is >= 0 and <= MaxAccuracy))
        {
            throw new ArgumentOutOfRangeException(nameof(accuracy), accuracy, $"Accuracy is 0 to {MaxAccuracy} m.");
        }

        Latitude = latitude;
        Longitude = longitude;
        Accuracy = accuracy;
    }

    public double Latitude { get; }

    public double Longitude { get; }

    public double Accuracy { get; }
}
