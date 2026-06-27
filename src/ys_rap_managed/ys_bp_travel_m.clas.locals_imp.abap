CLASS lhc_travel DEFINITION INHERITING FROM cl_abap_behavior_handler.
  PRIVATE SECTION.
    TYPES tt_travel_update TYPE TABLE FOR UPDATE ys_I_Travel_M.

    METHODS get_instance_features FOR INSTANCE FEATURES
      IMPORTING keys REQUEST requested_features FOR travel RESULT result.

    METHODS earlynumbering_create FOR NUMBERING
      IMPORTING entities FOR CREATE travel.

    METHODS acceptTravel FOR MODIFY
      IMPORTING keys FOR ACTION travel~acceptTravel RESULT result.

    METHODS copyTravel FOR MODIFY
      IMPORTING keys FOR ACTION travel~copyTravel.

    METHODS ReCalcTotalPrice FOR MODIFY
      IMPORTING keys FOR ACTION travel~ReCalcTotalPrice.

    METHODS rejectTravel FOR MODIFY
      IMPORTING keys FOR ACTION travel~rejectTravel RESULT result.

    METHODS calculateTotalPrice FOR DETERMINE ON MODIFY
      IMPORTING keys FOR travel~calculateTotalPrice.

    METHODS validateAgency FOR VALIDATE ON SAVE
      IMPORTING keys FOR travel~validateAgency.

    METHODS validateBookingFee FOR VALIDATE ON SAVE
      IMPORTING keys FOR travel~validateBookingFee.

    METHODS validateCurrencyCode FOR VALIDATE ON SAVE
      IMPORTING keys FOR travel~validateCurrencyCode.

    METHODS validateCustomer FOR VALIDATE ON SAVE
      IMPORTING keys FOR travel~validateCustomer.

    METHODS validateDates FOR VALIDATE ON SAVE
      IMPORTING keys FOR travel~validateDates.

    METHODS validateStatus FOR VALIDATE ON SAVE
      IMPORTING keys FOR travel~validateStatus.
    METHODS calc_totle_price FOR MODIFY
      IMPORTING keys FOR ACTION travel~calc_totle_price RESULT result.


    METHODS earlynumbering_cba_booking FOR NUMBERING
      IMPORTING entities FOR CREATE travel\_booking.

ENDCLASS.

CLASS lhc_travel IMPLEMENTATION.

  METHOD get_instance_features.
    READ ENTITIES OF ys_I_Travel_M IN LOCAL MODE
      ENTITY travel
        FIELDS (  travel_id overall_status )
        WITH CORRESPONDING #( keys )
      RESULT DATA(travels)
      FAILED failed.


    result = VALUE #( FOR travel IN travels
                       ( %tky                           = travel-%tky
                         %features-%action-rejecttravel = COND #( WHEN travel-overall_status = 'X'
                                                                  THEN if_abap_behv=>fc-o-disabled ELSE if_abap_behv=>fc-o-enabled  )
                         %features-%action-accepttravel = COND #( WHEN travel-overall_status = 'A'
                                                                  THEN if_abap_behv=>fc-o-disabled ELSE if_abap_behv=>fc-o-enabled   )
                         %assoc-_booking                = COND #( WHEN travel-overall_status = 'X'
                                                                  THEN if_abap_behv=>fc-o-disabled ELSE if_abap_behv=>fc-o-enabled   )

                      ) ).
  ENDMETHOD.

  METHOD earlynumbering_create.
    DATA:
      entity        TYPE STRUCTURE FOR CREATE ys_i_travel_m,
*      ls_travel     LIKE LINE OF mapped-travel,
      travel_id_max TYPE /dmo/travel_id.

*    Ensure Travel ID is not set yet (idempotent)- must be checked when BO is draft-enabled
    LOOP AT entities INTO entity WHERE travel_id IS NOT INITIAL.
*      MOVE-CORRESPONDING entity TO ls_travel.
*      APPEND ls_travel TO mapped-travel.
      APPEND CORRESPONDING #( entity ) TO mapped-travel.
    ENDLOOP.

    DATA(entities_wo_travelid)  = entities.
    DELETE entities_wo_travelid WHERE travel_id IS NOT INITIAL.

*    Get Numbers
    TRY.
        cl_numberrange_runtime=>number_get(
          EXPORTING
*          ignore_buffer     =
            nr_range_nr       = '01'
            object            = 'YS_TRV_M'
            quantity          = CONV #( lines( entities_wo_travelid ) )
*          subobject         =
*          toyear            =
          IMPORTING
            number            = DATA(number_range_key)
            returncode        = DATA(number_range_return_code)
            returned_quantity = DATA(number_range_returned_quantity)
        ).
*      CATCH cx_nr_object_not_found.
      CATCH cx_number_ranges INTO DATA(lx_number_ranges).
        LOOP AT entities_wo_travelid INTO entity.
          reported-travel = VALUE #( BASE reported-travel
            ( %cid = entity-%cid
              %key = entity-%key
              %msg = lx_number_ranges ) ).
          failed-travel = VALUE #( BASE failed-travel
            ( %cid  = entity-%cid
              %key  = entity-%key ) ).
        ENDLOOP.
        EXIT.
    ENDTRY.

    CASE number_range_return_code.
      WHEN '1'.
        " 1 - the returned number is in a critical range (specified under “percentage warning” in the object definition)
        LOOP AT entities_wo_travelid INTO entity.
          APPEND VALUE #( %cid = entity-%cid
                          %key = entity-%key
                          %msg = NEW /dmo/cm_flight_messages(
                          textid   = /dmo/cm_flight_messages=>number_range_depleted
                          severity = if_abap_behv_message=>severity-warning )
                        ) TO reported-travel.
        ENDLOOP.
      WHEN '2' OR '3'.
        " 2 - the last number of the interval was returned
        " 3 - if fewer numbers are available than requested,  the return code is 3
        LOOP AT entities_wo_travelid INTO entity.
          APPEND VALUE #( %cid = entity-%cid
                          %key = entity-%key
                          %msg = NEW /dmo/cm_flight_messages(
                          textid   = /dmo/cm_flight_messages=>not_sufficient_numbers
                          severity = if_abap_behv_message=>severity-warning )
                        ) TO reported-travel.
          APPEND VALUE #( %cid        = entity-%cid
                          %key        = entity-%key
                          %fail-cause = if_abap_behv=>cause-conflict
                        ) TO failed-travel.
        ENDLOOP.
        EXIT.
    ENDCASE.

    " At this point ALL entities get a number!
    ASSERT number_range_returned_quantity = lines( entities_wo_travelid ).

    travel_id_max = number_range_key - number_range_returned_quantity.
*    Set Travel ID
    LOOP AT entities_wo_travelid INTO entity.
      travel_id_max = travel_id_max + 1.
      entity-travel_id  = travel_id_max.
      APPEND VALUE #( %cid  = entity-%cid
                      %key  = entity-%key ) TO mapped-travel.
    ENDLOOP.
  ENDMETHOD.

  METHOD acceptTravel.
*    Modify in local mode: BO-related updates that are not relevant for authorization checks
    MODIFY ENTITIES OF ys_i_travel_m IN LOCAL MODE
      ENTITY travel
        UPDATE FIELDS ( overall_status )
          WITH VALUE #( FOR key IN keys ( %tky  = key-%tky
                                          overall_status  = 'A' ) ).
*    Read changed data for action result
    READ ENTITIES OF ys_i_travel_m IN LOCAL MODE
      ENTITY travel
        ALL FIELDS WITH CORRESPONDING #( keys )
      RESULT DATA(travels).

    result  = VALUE #( FOR travel IN travels ( %tky = travel-%tky
                                               %param = travel ) ).
  ENDMETHOD.

  METHOD copyTravel.
    DATA:
      travels       TYPE TABLE FOR CREATE ys_i_travel_m\\travel,
      bookings_cba  TYPE TABLE FOR CREATE ys_i_travel_m\\travel\_Booking,
      booksuppl_cba TYPE TABLE FOR CREATE ys_i_travel_m\\booking\_booksupplement.


    READ TABLE keys WITH KEY %cid = '' INTO DATA(key_with_inital_cid).
    ASSERT key_with_inital_cid IS INITIAL.

    READ ENTITIES OF ys_i_travel_m IN LOCAL MODE
      ENTITY travel
        ALL FIELDS WITH CORRESPONDING #( keys )
      RESULT DATA(travel_read_result).

    READ ENTITIES OF ys_i_travel_m IN LOCAL MODE
      ENTITY travel BY \_booking
        ALL FIELDS WITH CORRESPONDING #( travel_read_result )
      RESULT DATA(book_read_result).

    READ ENTITIES OF ys_i_travel_m IN LOCAL MODE
      ENTITY booking BY \_booksupplement
        ALL FIELDS WITH CORRESPONDING #( book_read_result )
      RESULT DATA(booksuppl_read_data).

    LOOP AT keys INTO DATA(key).
      READ TABLE travel_read_result ASSIGNING FIELD-SYMBOL(<travel>) WITH KEY id COMPONENTS %tky = key-%tky.
      IF sy-subrc EQ 0.
*        Fill travel container for creating new travel instance
        APPEND INITIAL LINE TO travels ASSIGNING FIELD-SYMBOL(<new_travel>).
        <new_travel>-%cid = key-%cid.
        <new_travel>-%data  = CORRESPONDING #( <travel>-%data EXCEPT travel_id ).
        <new_travel>-begin_date = cl_abap_context_info=>get_system_date( ).
        <new_travel>-end_date   = cl_abap_context_info=>get_system_date( ) + 30.
        <new_travel>-overall_status = 'O'. ""Set to open to allow an editable instance

        "Fill %cid_ref of travel as instance identifier for cba booking
        APPEND INITIAL LINE TO bookings_cba ASSIGNING FIELD-SYMBOL(<bookings_cba>).
        <bookings_cba>-%cid_ref = key-%cid.
        LOOP AT book_read_result ASSIGNING FIELD-SYMBOL(<booking>) USING KEY entity WHERE travel_id = <travel>-travel_id.
          "Fill booking container for creating booking with cba
          APPEND INITIAL LINE TO <bookings_cba>-%target ASSIGNING FIELD-SYMBOL(<new_booking>).
          <new_booking>-%cid  = |{ <booking>-travel_id }{ <booking>-booking_id }|.
          <new_booking>-%data = CORRESPONDING #( <booking>-%data EXCEPT travel_id ).
          <new_booking>-booking_status = 'N'.

          APPEND INITIAL LINE TO booksuppl_cba ASSIGNING FIELD-SYMBOL(<booksuppl_cba>).
          <booksuppl_cba>-%cid_ref  = <new_booking>-%cid.
          LOOP AT booksuppl_read_data ASSIGNING FIELD-SYMBOL(<booksuppl>) USING KEY entity
                                                                          WHERE travel_id = <booking>-travel_id
                                                                          AND booking_id  = <booking>-booking_id.
            "Fill booksuppl container for creating supplement with cba
            APPEND INITIAL LINE TO <booksuppl_cba>-%target ASSIGNING FIELD-SYMBOL(<new_booksuppl>).
            <new_booksuppl>-%cid  = |{ <booksuppl>-travel_id }{ <booksuppl>-booking_id }{ <booksuppl>-booking_supplement_id }|.
            <new_booksuppl>-%data = CORRESPONDING #( <booksuppl> EXCEPT travel_id booking_id ).
          ENDLOOP.
        ENDLOOP.
      ELSE.
        failed-travel = VALUE #( BASE failed-travel
          ( %cid  = key-%cid
            travel_id = key-travel_id
            %fail = VALUE #( cause = if_abap_behv=>cause-not_found ) ) ).
      ENDIF.
    ENDLOOP.

*    create new BO instance
    MODIFY ENTITIES OF ys_i_travel_m IN LOCAL MODE
      ENTITY travel
        CREATE FIELDS ( agency_id customer_id begin_date end_date booking_fee total_price currency_code overall_status description )
          WITH travels
        CREATE BY \_booking FIELDS ( booking_id booking_date customer_id carrier_id connection_id flight_date flight_price currency_code booking_status )
          WITH bookings_cba
      ENTITY booking
        CREATE BY \_BookSupplement FIELDS ( booking_supplement_id supplement_id price currency_code )
          WITH booksuppl_cba
      MAPPED DATA(mapped_create).

    mapped-travel = mapped_create-travel.
  ENDMETHOD.

  METHOD ReCalcTotalPrice.
    TYPES: BEGIN OF ty_amount_per_currencycode,
             amount        TYPE /dmo/total_price,
             currency_code TYPE /dmo/currency_code,
           END OF ty_amount_per_currencycode.
    DATA: amounts_per_currencycode TYPE STANDARD TABLE OF ty_amount_per_currencycode.

    READ ENTITIES OF ys_i_travel_m IN LOCAL MODE
      ENTITY travel
        FIELDS ( booking_fee currency_code )
        WITH CORRESPONDING #( keys )
      RESULT DATA(travels).

    READ ENTITIES OF ys_i_travel_m IN LOCAL MODE
      ENTITY travel BY \_booking
        FIELDS ( flight_price currency_code )
        WITH CORRESPONDING #( travels )
      RESULT DATA(bookings).

    READ ENTITIES OF ys_i_travel_m IN LOCAL MODE
      ENTITY booking BY \_BookSupplement
        FIELDS ( price currency_code )
        WITH CORRESPONDING #( bookings )
      RESULT DATA(bookingsupplements).

    LOOP AT travels ASSIGNING FIELD-SYMBOL(<travel>) WHERE currency_code IS NOT INITIAL.
      CLEAR: amounts_per_currencycode[].
      amounts_per_currencycode  = VALUE #( ( amount = <travel>-booking_fee
                                             currency_code  = <travel>-currency_code ) ).

      LOOP AT bookings INTO DATA(ls_booking) USING KEY id WHERE travel_id = <travel>-travel_id
                                                          AND currency_code IS NOT INITIAL.
        COLLECT VALUE ty_amount_per_currencycode( amount = ls_booking-flight_price
                                                  currency_code = ls_booking-currency_code )
        INTO amounts_per_currencycode.
      ENDLOOP.

      LOOP AT bookingsupplements INTO DATA(ls_bookingsuppl) USING KEY id
        WHERE travel_id = <travel>-travel_id
        AND currency_code IS NOT INITIAL.
        COLLECT VALUE ty_amount_per_currencycode( amount = ls_bookingsuppl-price
                                                  currency_code = ls_bookingsuppl-currency_code )
        INTO amounts_per_currencycode.
      ENDLOOP.

      CLEAR: <travel>-total_price.
      LOOP AT amounts_per_currencycode INTO DATA(ls_amount).
        IF ls_amount-currency_code EQ <travel>-currency_code.
          <travel>-total_price += ls_amount-amount.
        ELSE.
          /dmo/cl_flight_amdp=>convert_currency(
             EXPORTING
               iv_amount                   =  ls_amount-amount
               iv_currency_code_source     =  ls_amount-currency_code
               iv_currency_code_target     =  <travel>-currency_code
               iv_exchange_rate_date       =  cl_abap_context_info=>get_system_date( )
             IMPORTING
               ev_amount                   = DATA(total_booking_price_per_curr)
            ).
          <travel>-total_price += total_booking_price_per_curr.
        ENDIF.
      ENDLOOP.
    ENDLOOP.

*    更新
    MODIFY ENTITIES OF ys_i_travel_m IN LOCAL MODE
      ENTITY travel
        UPDATE FIELDS ( total_price )
        WITH CORRESPONDING #( travels ).
  ENDMETHOD.

  METHOD rejectTravel.
    MODIFY ENTITIES OF ys_i_travel_m IN LOCAL MODE
      ENTITY travel
        UPDATE FIELDS ( overall_status )
        WITH VALUE #( FOR key IN keys ( %tky  = key-%tky
                                        overall_status = 'X' ) ).
    READ ENTITIES OF ys_i_travel_m IN LOCAL MODE
      ENTITY travel
        ALL FIELDS WITH CORRESPONDING #( keys )
      RESULT DATA(travels).

    result  = VALUE #( FOR travel IN travels ( %tky = travel-%tky
                                               %param = travel ) ).
    LOOP AT keys INTO DATA(ls_key).
      APPEND VALUE #( %tky  = ls_key-%tky
                      %msg  = new_message_with_text(
                                  severity  = if_abap_behv_message=>severity-success
                                  text      = '完成拒绝！' )  ) TO reported-travel.
    ENDLOOP.
  ENDMETHOD.

  METHOD calculateTotalPrice.
    MODIFY ENTITIES OF ys_i_travel_m IN LOCAL MODE
      ENTITY travel
        EXECUTE ReCalcTotalPrice
        FROM CORRESPONDING #( keys ).
  ENDMETHOD.

  METHOD validateAgency.
    READ ENTITIES OF ys_i_travel_m IN LOCAL MODE
      ENTITY travel
        FIELDS ( agency_id ) WITH CORRESPONDING #( keys )
      RESULT DATA(travels).

    WITH +cte AS ( SELECT DISTINCT agency_id FROM @travels AS zdata )
      SELECT FROM +cte AS a
        JOIN /dmo/agency AS b ON b~agency_id = a~agency_id
        FIELDS a~agency_id
        ORDER BY a~agency_id
        INTO TABLE @DATA(lt_agency).

    LOOP AT travels INTO DATA(travel).
      IF travel-agency_id IS INITIAL
        OR NOT line_exists( lt_agency[ agency_id = travel-agency_id ] ).
        APPEND INITIAL LINE TO failed-travel ASSIGNING FIELD-SYMBOL(<failed_travel>).
        <failed_travel>-%tky  = travel-%tky.
        <failed_travel>-%fail = VALUE #( cause = if_abap_behv=>cause-not_found ).

        APPEND INITIAL LINE TO reported-travel ASSIGNING FIELD-SYMBOL(<reported_travel>).
        <reported_travel>-%tky  = travel-%tky.
        <reported_travel>-%msg  = new_message_with_text(
          severity = if_abap_behv_message=>severity-error
          text  = '旅行社编号不存在！' ).
        <reported_travel>-%element-agency_id  = if_abap_behv=>mk-on.
      ENDIF.
    ENDLOOP.
  ENDMETHOD.

  METHOD validateBookingFee.

    READ ENTITIES OF ys_I_Travel_M IN LOCAL MODE
      ENTITY travel
        FIELDS ( booking_fee )
        WITH CORRESPONDING #( keys )
      RESULT DATA(travels).

    LOOP AT travels INTO DATA(travel) WHERE booking_fee < 0.
      " Raise message for booking fee < 0
      APPEND VALUE #( %tky                 = travel-%tky ) TO failed-travel.
      APPEND VALUE #( %tky                 = travel-%tky
                      %msg                 = NEW /dmo/cm_flight_messages(
                      textid   = /dmo/cm_flight_messages=>booking_fee_invalid
                      severity = if_abap_behv_message=>severity-error )
                      %element-booking_fee = if_abap_behv=>mk-on
                    ) TO reported-travel.
    ENDLOOP.
  ENDMETHOD.

  METHOD validateCurrencyCode.
    READ ENTITIES OF ys_I_Travel_M IN LOCAL MODE
      ENTITY travel
        FIELDS ( currency_code )
        WITH CORRESPONDING #( keys )
      RESULT DATA(travels).

    DATA: currencies TYPE SORTED TABLE OF I_Currency WITH UNIQUE KEY currency.

    currencies = CORRESPONDING #(  travels DISCARDING DUPLICATES MAPPING currency = currency_code EXCEPT * ).
    DELETE currencies WHERE currency IS INITIAL.

    IF currencies IS NOT INITIAL.
      SELECT FROM I_Currency FIELDS currency
        FOR ALL ENTRIES IN @currencies
        WHERE currency = @currencies-currency
        INTO TABLE @DATA(currency_db).
    ENDIF.


    LOOP AT travels INTO DATA(travel).
      IF travel-currency_code IS INITIAL.
        " Raise message for empty Currency
        APPEND VALUE #( %tky                   = travel-%tky ) TO failed-travel.
        APPEND VALUE #( %tky                   = travel-%tky
                        %msg                   = NEW /dmo/cm_flight_messages(
                        textid   = /dmo/cm_flight_messages=>currency_required
                        severity = if_abap_behv_message=>severity-error )
                        %element-currency_code = if_abap_behv=>mk-on
                      ) TO reported-travel.
      ELSEIF NOT line_exists( currency_db[ currency = travel-currency_code ] ).
        " Raise message for not existing Currency
        APPEND VALUE #( %tky                   = travel-%tky ) TO failed-travel.
        APPEND VALUE #( %tky                   = travel-%tky
                        %msg                   = NEW /dmo/cm_flight_messages(
                        textid        = /dmo/cm_flight_messages=>currency_not_existing
                        severity      = if_abap_behv_message=>severity-error
                        currency_code = travel-currency_code )
                        %element-currency_code = if_abap_behv=>mk-on
                      ) TO reported-travel.
      ENDIF.
    ENDLOOP.
  ENDMETHOD.

  METHOD validateCustomer.
    READ ENTITIES OF ys_i_travel_m IN LOCAL MODE
      ENTITY travel
        FIELDS ( customer_id )
        WITH CORRESPONDING #( keys )
      RESULT DATA(travels).

    WITH +cte AS ( SELECT DISTINCT customer_id FROM @travels AS zdata )
      SELECT FROM +cte AS a
        JOIN /dmo/customer AS b ON b~customer_id = a~customer_id
        FIELDS a~customer_id
        ORDER BY a~customer_id
        INTO TABLE @DATA(lt_customer).

    LOOP AT travels INTO DATA(travel).
      IF travel-customer_id IS INITIAL
        OR NOT line_exists( lt_customer[ customer_id = travel-customer_id ] ).
        APPEND INITIAL LINE TO failed-travel ASSIGNING FIELD-SYMBOL(<failed_travel>).
        <failed_travel>-%tky  = travel-%tky.
        <failed_travel>-%fail = VALUE #( cause = if_abap_behv=>cause-not_found ).

        APPEND INITIAL LINE TO reported-travel ASSIGNING FIELD-SYMBOL(<reported_travel>).
        <reported_travel>-%tky  = travel-%tky.
        <reported_travel>-%msg  = new_message_with_text(
          severity = if_abap_behv_message=>severity-error
          text  = '客户编号不存在！' ).
        <reported_travel>-%element-customer_id  = if_abap_behv=>mk-on.
      ENDIF.
    ENDLOOP.
  ENDMETHOD.

  METHOD validateDates.
    READ ENTITIES OF ys_I_Travel_M IN LOCAL MODE
      ENTITY travel
        FIELDS ( begin_date end_date )
        WITH CORRESPONDING #( keys )
      RESULT DATA(travels).

    LOOP AT travels INTO DATA(travel).

      IF travel-end_date < travel-begin_date.  "end_date before begin_date

        APPEND VALUE #( %tky = travel-%tky ) TO failed-travel.

        APPEND VALUE #( %tky                = travel-%tky
                        %msg                = NEW /dmo/cm_flight_messages(
                        textid     = /dmo/cm_flight_messages=>begin_date_bef_end_date
                        severity   = if_abap_behv_message=>severity-error
                        begin_date = travel-begin_date
                        end_date   = travel-end_date
                        travel_id  = travel-travel_id )
                        %element-begin_date = if_abap_behv=>mk-on
                        %element-end_date   = if_abap_behv=>mk-on
        ) TO reported-travel.

      ELSEIF travel-begin_date < cl_abap_context_info=>get_system_date( ).  "begin_date must be in the future

        APPEND VALUE #( %tky        = travel-%tky ) TO failed-travel.

        APPEND VALUE #( %tky                = travel-%tky
                        %msg                = NEW /dmo/cm_flight_messages(
                        textid   = /dmo/cm_flight_messages=>begin_date_on_or_bef_sysdate
                        severity = if_abap_behv_message=>severity-error )
                        %element-begin_date = if_abap_behv=>mk-on
                        %element-end_date   = if_abap_behv=>mk-on
                      ) TO reported-travel.
      ENDIF.

    ENDLOOP.
  ENDMETHOD.

  METHOD validateStatus.
    READ ENTITIES OF ys_I_Travel_M IN LOCAL MODE
        ENTITY travel
          FIELDS ( overall_status )
          WITH CORRESPONDING #( keys )
        RESULT DATA(travels).

    LOOP AT travels INTO DATA(travel).
      CASE travel-overall_status.
        WHEN 'O'.  " Open
        WHEN 'X'.  " Cancelled
        WHEN 'A'.  " Accepted

        WHEN OTHERS.
          APPEND VALUE #( %tky = travel-%tky ) TO failed-travel.

          APPEND VALUE #( %tky                    = travel-%tky
                          %msg                    = NEW /dmo/cm_flight_messages(
                          textid   = /dmo/cm_flight_messages=>status_invalid
                          severity = if_abap_behv_message=>severity-error
                          status   = travel-overall_status )
                          %element-overall_status = if_abap_behv=>mk-on
                        ) TO reported-travel.
      ENDCASE.

    ENDLOOP.
  ENDMETHOD.

  METHOD earlynumbering_cba_booking.
    DATA: max_booking_id TYPE /dmo/booking_id.

    READ ENTITIES OF ys_I_Travel_M IN LOCAL MODE
      ENTITY travel BY \_booking
        FROM CORRESPONDING #( entities )
        LINK DATA(bookings).

    " Loop over all unique TravelIDs
    LOOP AT entities ASSIGNING FIELD-SYMBOL(<travel>) GROUP BY <travel>-travel_id.

      " Get highest booking_id from existing bookings belonging to travel
      max_booking_id = REDUCE #( INIT max = CONV /dmo/booking_id( '0' )
                                 FOR  booking IN bookings USING KEY entity WHERE ( source-travel_id  = <travel>-travel_id )
                                 NEXT max = COND /dmo/booking_id( WHEN booking-target-booking_id > max
                                                                    THEN booking-target-booking_id
                                                                    ELSE max )
                               ).
      " Get highest assigned booking_id from incoming entities, eg from internal operations
      max_booking_id = REDUCE #( INIT max = max_booking_id
                                 FOR  entity IN entities USING KEY entity WHERE ( travel_id  = <travel>-travel_id )
                                 FOR  target IN entity-%target
                                 NEXT max = COND /dmo/booking_id( WHEN   target-booking_id > max
                                                                    THEN target-booking_id
                                                                    ELSE max )
                               ).

      " Assign new booking-ids if not already assigned
      LOOP AT <travel>-%target ASSIGNING FIELD-SYMBOL(<booking_wo_numbers>).
        APPEND CORRESPONDING #( <booking_wo_numbers> ) TO mapped-booking ASSIGNING FIELD-SYMBOL(<mapped_booking>).
        IF <booking_wo_numbers>-booking_id IS INITIAL.
          max_booking_id += 10 .
          <mapped_booking>-booking_id = max_booking_id .
        ENDIF.
      ENDLOOP.

    ENDLOOP.
  ENDMETHOD.

  METHOD calc_totle_price.
    MODIFY ENTITIES OF ys_i_travel_m IN LOCAL MODE
      ENTITY travel
        EXECUTE ReCalcTotalPrice
        FROM CORRESPONDING #( keys ).

    READ ENTITIES OF ys_i_travel_m IN LOCAL MODE
      ENTITY travel
        ALL FIELDS WITH CORRESPONDING #( keys )
      RESULT DATA(travels).

    result  = VALUE #( FOR travel IN travels ( %tky = travel-%tky
                                               %param = travel ) ).
  ENDMETHOD.

ENDCLASS.

CLASS lsc_YS_I_TRAVEL_M DEFINITION INHERITING FROM cl_abap_behavior_saver.
  PROTECTED SECTION.

    METHODS save_modified REDEFINITION.

    METHODS cleanup_finalize REDEFINITION.

ENDCLASS.

CLASS lsc_YS_I_TRAVEL_M IMPLEMENTATION.

  METHOD save_modified.
  ENDMETHOD.

  METHOD cleanup_finalize.
  ENDMETHOD.

ENDCLASS.
