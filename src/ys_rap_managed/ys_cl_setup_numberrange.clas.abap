CLASS ys_cl_setup_numberrange DEFINITION
  PUBLIC
  FINAL
  CREATE PUBLIC .

  PUBLIC SECTION.

    INTERFACES if_oo_adt_classrun .
  PROTECTED SECTION.
  PRIVATE SECTION.
ENDCLASS.



CLASS ys_cl_setup_numberrange IMPLEMENTATION.


  METHOD if_oo_adt_classrun~main.
    DATA: lv_object TYPE cl_numberrange_intervals=>nr_object.
    lv_object = 'YS_TRV_M' .

*    " 1. 创建编号范围对象
*    TRY.
*        cl_numberrange_objects=>create(
*          EXPORTING
*            attributes = VALUE cl_numberrange_objects=>nr_attributes(
*              object       = lv_object
*              domlen       = 'NUMC8'       " 8位数字编号
*              percentage   = 10            " 缓冲区百分比
*              devclass     = 'ZLOCAL'      " 你的包名
*              corrnr       = '' )          " 本地对象
*        ).
*        out->write( |编号范围对象 { lv_object } 创建成功| ).
*      CATCH cx_number_ranges INTO DATA(lx_create).
*        out->write( |对象已存在或创建失败: { lx_create->get_text( ) }| ).
*    ENDTRY.

    " 2. 创建间隔
    TRY.
        cl_numberrange_intervals=>create(
          EXPORTING
            object  = lv_object
            interval = VALUE #(
              ( nrrangenr  = '01'
                fromnumber = '00000001'
                tonumber   = '99999999'
                procind    = 'I' ) )       " I = Insert
        ).
        out->write( |间隔 01 创建成功 (00000001 - 99999999)| ).
      CATCH cx_number_ranges INTO DATA(lx_interval).
        out->write( |间隔创建失败: { lx_interval->get_text( ) }| ).
    ENDTRY.
  ENDMETHOD.
ENDCLASS.
