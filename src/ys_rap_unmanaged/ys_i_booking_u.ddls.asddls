@AbapCatalog.viewEnhancementCategory: [#NONE]
//@AccessControl.authorizationCheck: #NOT_REQUIRED
@EndUserText.label: 'Booking view'
//@Metadata.ignorePropagatedAnnotations: true

define view entity ys_i_booking_u
  as select from /dmo/booking as Booking

  association        to parent ys_i_travel_u as _Travel     on  $projection.TravelID = _Travel.TravelID
//  composition [0..*] of ys_i_bookingsupplement_u as _BookSupplement

  association [1..1] to /DMO/I_Customer      as _Customer   on  $projection.CustomerID = _Customer.CustomerID
  association [1..1] to /DMO/I_Carrier       as _Carrier    on  $projection.AirlineID = _Carrier.AirlineID
  association [1..1] to /DMO/I_Connection    as _Connection on  $projection.AirlineID    = _Connection.AirlineID
                                                            and $projection.ConnectionID = _Connection.ConnectionID
{
  key Booking.travel_id     as TravelID,

  key Booking.booking_id    as BookingID,

      Booking.booking_date  as BookingDate,

      Booking.customer_id   as CustomerID,

      Booking.carrier_id    as AirlineID,

      Booking.connection_id as ConnectionID,

      Booking.flight_date   as FlightDate,

      @Semantics.amount.currencyCode: 'CurrencyCode'
      Booking.flight_price  as FlightPrice,

      Booking.currency_code as CurrencyCode,

//      _Travel.LastChangedAt as LastChangedAt, -- Take over ETag from parent

      /* Associations */
      _Travel,
//      _BookSupplement,
      _Customer,
      _Carrier,
      _Connection
}
