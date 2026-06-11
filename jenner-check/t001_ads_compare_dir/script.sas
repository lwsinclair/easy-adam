/* ---------------------------------------------------------------------------
 * Jenner 兼容性 bundle —— 改编自 src/utf8/ads_compare_dir.sas (%ads_compare_dir)
 *
 * 本 bundle 在自带的小样本数据上运行 %ads_compare_dir 的核心比较逻辑：
 * 用 LIBNAME 指向两个分析数据集目录、用 dictionary.members / dictionary.tables
 * 枚举同名成员、对每个成员调用 PROC COMPARE、再用 &SYSINFO 返回码的位掩码
 * 解码成中文结论（与宏中的 sysinfo_p0 ~ sysinfo_p15 完全一致），最后用
 * catq("DT", ...) 拼装 result 列。base/ 与 compare/ 两个库由下面的 DATA 步
 * 生成（ADSL 完全一致、ADAE 存在不同值、ADVS 仅存在于 base），用于替代真实
 * 项目目录中的 sas7bdat 文件。
 * ------------------------------------------------------------------------- */

/* 生成两个分析数据集目录（替代真实项目中的 base_dir / compare_dir） */
libname tmp_b "base";
libname tmp_c "compare";

/* ADSL：两边完全一致 */
data tmp_b.adsl;
    input usubjid $ trt01p $ age;
    datalines;
S001 Placebo 45
S002 DrugA 52
;
run;
data tmp_c.adsl;
    input usubjid $ trt01p $ age;
    datalines;
S001 Placebo 45
S002 DrugA 52
;
run;

/* ADAE：compare 中存在不同值 */
data tmp_b.adae;
    input usubjid $ aeterm $20.;
    datalines;
S001 HEADACHE
S002 NAUSEA
;
run;
data tmp_c.adae;
    input usubjid $ aeterm $20.;
    datalines;
S001 HEADACHE
S002 DIZZINESS
;
run;

/* ADVS：仅存在于 base */
data tmp_b.advs;
    input usubjid $ vsstresn;
    datalines;
S001 72
;
run;

/* 构建成员名对照表（同 %ads_compare_dir 中的 tmp_map） */
proc sql noprint;
    create table tmp_member_base    as select * from dictionary.members where libname = "TMP_B";
    create table tmp_member_compare as select * from dictionary.members where libname = "TMP_C";
    create table tmp_map as
        select
            b.libname as b_libname,
            b.memname as b_memname,
            c.libname as c_libname,
            c.memname as c_memname
        from tmp_member_base as b full join tmp_member_compare as c on b.memname = c.memname
        order by b_memname, c_memname;

    /* 两个库中都存在的数据集，逐个比较 */
    select b_memname into :memname_list separated by "," from tmp_map where b_memname = c_memname;
    %let memname_list_n = &sqlobs;
quit;

/* 逐个成员运行 PROC COMPARE，记录 &SYSINFO 返回码 */
%let si_1 = 0;
%let si_2 = 0;
%macro _noop;; %mend; %_noop;

%let memname_1 = %scan(&memname_list, 1, %str(,));
proc compare base = tmp_b.&memname_1 compare = tmp_c.&memname_1 noprint;
run;
%let si_1 = &sysinfo;

%let memname_2 = %scan(&memname_list, 2, %str(,));
proc compare base = tmp_b.&memname_2 compare = tmp_c.&memname_2 noprint;
run;
%let si_2 = &sysinfo;

/* 解码返回码并拼装结果（位含义与 %ads_compare_dir 完全一致） */
data tmp_result;
    length b_memname c_memname $32 result $1000;
    do _i = 1 to 2;
        if _i = 1 then do; b_memname = "&memname_1"; c_memname = "&memname_1"; sysinfo = &si_1; end;
        else           do; b_memname = "&memname_2"; c_memname = "&memname_2"; sysinfo = &si_2; end;

        sysinfo_p0  = ifc(band(sysinfo, 2**0),  "数据集标签不一致", "");
        sysinfo_p1  = ifc(band(sysinfo, 2**1),  "数据集类型不一致", "");
        sysinfo_p2  = ifc(band(sysinfo, 2**2),  "存在输入格式不同的变量", "");
        sysinfo_p3  = ifc(band(sysinfo, 2**3),  "存在输出格式不同的变量", "");
        sysinfo_p4  = ifc(band(sysinfo, 2**4),  "存在长度不同的变量", "");
        sysinfo_p5  = ifc(band(sysinfo, 2**5),  "存在标签不同的变量", "");
        sysinfo_p6  = ifc(band(sysinfo, 2**6),  "base 数据集存在 compare 数据集没有的观测", "");
        sysinfo_p7  = ifc(band(sysinfo, 2**7),  "compare 数据集存在 base 数据集没有的观测", "");
        sysinfo_p8  = ifc(band(sysinfo, 2**8),  "base 数据集存在 compare 数据集没有的 BY 组", "");
        sysinfo_p9  = ifc(band(sysinfo, 2**9),  "compare 数据集存在 base 数据集没有的 BY 组", "");
        sysinfo_p10 = ifc(band(sysinfo, 2**10), "base 数据集存在 compare 数据集没有的变量", "");
        sysinfo_p11 = ifc(band(sysinfo, 2**11), "compare 数据集存在 base 数据集没有的变量", "");
        sysinfo_p12 = ifc(band(sysinfo, 2**12), "存在不同值", "");
        sysinfo_p13 = ifc(band(sysinfo, 2**13), "变量类型冲突", "");
        sysinfo_p14 = ifc(band(sysinfo, 2**14), "BY 变量不匹配", "");
        sysinfo_p15 = ifc(band(sysinfo, 2**15), "致命错误：未进行比较", "");

        result = catq("DT", ", ", sysinfo_p0,  sysinfo_p1,  sysinfo_p2,  sysinfo_p3,
                                  sysinfo_p4,  sysinfo_p5,  sysinfo_p6,  sysinfo_p7,
                                  sysinfo_p8,  sysinfo_p9,  sysinfo_p10, sysinfo_p11,
                                  sysinfo_p12, sysinfo_p13, sysinfo_p14, sysinfo_p15);
        output;
    end;
    keep b_memname c_memname sysinfo result;
run;

/* 输出比较结果数据集（同宏的 outdata，附中文标签） */
proc sql;
    create table diff_ads as
        select
            b_memname label = "基准数据集",
            c_memname label = "比较数据集",
            result    label = "结果"
        from tmp_result;
quit;

proc print data = diff_ads label noobs;
run;
