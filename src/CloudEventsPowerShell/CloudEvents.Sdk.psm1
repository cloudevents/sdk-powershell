# **************************************************************************
#  Copyright (c) Cloud Native Foundation.
#  SPDX-License-Identifier: Apache-2.0
# **************************************************************************

$xmlDataSerilizationLibPath = Join-Path (Join-Path $PSScriptRoot 'dataserialization') 'xml.ps1'
. $xmlDataSerilizationLibPath

function Assert-CloudEventDataSchema {
    param(
        [System.Uri]
        $DataSchema
    )

    if ($null -eq $DataSchema) {
        throw 'DataSchema cannot be null or empty.'
    }

    if (-not $DataSchema.IsAbsoluteUri) {
        throw 'DataSchema must be an absolute URI.'
    }
}

function New-CloudEvent {
    <#
   .SYNOPSIS
   This function creates a new cloud event.


   .DESCRIPTION
   This function creates a new cloud event object with the provided parameters.
   The result cloud event object has no data. Use Set-CloudEvent*Data functions to
   add data to the cloud event object.

   .PARAMETER Type
   Specifies the 'type' attribute of the cloud event.

   .PARAMETER Source
   Specifies the 'source' attribute of the cloud event.

   .PARAMETER Id
   Specifies the 'id' attribute of the cloud event.

   .PARAMETER Time
   Specifies the 'time' attribute of the cloud event. A missing or null pipeline
   property is replaced with the current time.

   .PARAMETER DataSchema
   Specifies the absolute URI of the schema that the cloud event 'data' adheres to.

   .EXAMPLE
   New-CloudEvent -Type 'com.example.object.deleted.v2' -Source 'mailto:cncf-wg-serverless@lists.cncf.io' -Id '6e8bc430-9c3a-11d9-9669-0800200c9a66' -Time (Get-Date)

   Creates a cloud event with Type, Source, Id, and Time

   .EXAMPLE
   [pscustomobject]@{ Type = 'com.example.created'; Source = 'urn:example' } | New-CloudEvent

   Creates an event from pipeline properties and generates its Id and Time.

   .EXAMPLE
   $records | New-CloudEvent -DataSchema { $_.SchemaUri } -Time { $_.EventTime }

   Resolves the schema and time separately for each pipeline record.

   .INPUTS
   System.Management.Automation.PSObject with Type, Source, Id, Time, and/or DataSchema properties.

   .OUTPUTS
   CloudNative.CloudEvents.CloudEvent
#>

    [OutputType([CloudNative.CloudEvents.CloudEvent])]
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true, ValueFromPipelineByPropertyName = $true)]
        [ValidateNotNullOrEmpty()]
        [string]
        $Type,

        [Parameter(Mandatory = $true, ValueFromPipelineByPropertyName = $true)]
        [ValidateNotNullOrEmpty()]
        [System.Uri]
        $Source,

        [Parameter(Mandatory = $false, ValueFromPipelineByPropertyName = $true)]
        [ValidateNotNullOrEmpty()]
        [string]
        $Id,

        [Parameter(Mandatory = $false, ValueFromPipelineByPropertyName = $true)]
        [Nullable[DateTime]]
        $Time,

        [Parameter(Mandatory = $false, ValueFromPipelineByPropertyName = $true)]
        [System.Uri]
        $DataSchema
    )

    BEGIN {
        $explicitId = $PSBoundParameters.ContainsKey('Id')
        $explicitTime = $PSBoundParameters.ContainsKey('Time')
        $explicitDataSchema = $PSBoundParameters.ContainsKey('DataSchema')

        if ($explicitTime -and $null -eq $PSBoundParameters['Time']) {
            throw 'Time cannot be null or empty.'
        }

        if ($explicitDataSchema -and $null -eq $PSBoundParameters['DataSchema']) {
            throw 'DataSchema cannot be null or empty.'
        }
    }

    PROCESS {
        $eventDataSchema = $null

        if (-not $explicitId -and
            (-not $MyInvocation.ExpectingInput -or $null -eq $_.PSObject.Properties['Id'])) {
            $Id = [Guid]::NewGuid().ToString()
        }

        if (-not $explicitTime -and
            (-not $MyInvocation.ExpectingInput -or
                $null -eq $_.PSObject.Properties['Time'] -or
                $null -eq $_.PSObject.Properties['Time'].Value)) {
            $Time = Get-Date
        }
        elseif ($explicitTime -and $null -eq $Time) {
            throw 'Time cannot be null or empty.'
        }

        $cloudEvent = New-Object `
            -TypeName 'CloudNative.CloudEvents.CloudEvent' `
            -ArgumentList @(
            $Type,
            $Source,
            $Id,
            $Time,
            @())

        $recordDataSchema = $null
        if ($MyInvocation.ExpectingInput) {
            $recordDataSchema = $_.PSObject.Properties['DataSchema']
        }

        if ($explicitDataSchema) {
            $eventDataSchema = $DataSchema
        }
        elseif ($null -ne $recordDataSchema) {
            $eventDataSchema = $recordDataSchema.Value
            if ($null -ne $eventDataSchema) {
                $eventDataSchema = [System.Uri]$eventDataSchema
            }
        }

        if ($explicitDataSchema -or $null -ne $eventDataSchema) {
            Assert-CloudEventDataSchema $eventDataSchema
            $cloudEvent.DataSchema = $eventDataSchema
        }

        Write-Output $cloudEvent
    }
}

#region Set Data Functions
function Set-CloudEventData {
    <#
   .SYNOPSIS
   This function sets data in a cloud event.

   .DESCRIPTION
   This function sets data in a cloud event object with the provided parameters.

   .PARAMETER CloudEvent
   Specifies the cloud event object that receives the data.

   .PARAMETER Data
   Specifies the data object for the cloud event 'data' attribute.

   .PARAMETER DataContentType
   Specifies the 'datacontenttype' attribute of the cloud event.

   .PARAMETER DataSchema
   Specifies the absolute URI of the schema that the cloud event 'data' adheres to.
   If omitted, the existing 'dataschema' attribute is preserved.

   .INPUTS
   System.Management.Automation.PSObject with CloudEvent, Data, DataContentType, or DataSchema properties.

   .OUTPUTS
   CloudNative.CloudEvents.CloudEvent

   .EXAMPLE
   $cloudEvent = New-CloudEvent -Type 'com.example.object.deleted.v2' -Source 'mailto:cncf-wg-serverless@lists.cncf.io' -Id '6e8bc430-9c3a-11d9-9669-0800200c9a66' -Time (Get-Date)
   $cloudEvent | Set-CloudEventData -Data '<much wow="xml"/>' -DataContentType 'application/xml'

   Sets xml data to the cloud event

   .EXAMPLE
   [pscustomobject]@{
       CloudEvent = $cloudEvent
       Data = 'Hello'
       DataContentType = 'text/plain'
   } | Set-CloudEventData

   Sets data from pipeline properties.
#>

    [OutputType([CloudNative.CloudEvents.CloudEvent])]
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true, ValueFromPipeline = $true, ValueFromPipelineByPropertyName = $true)]
        [Alias('InputObject', 'Event')]
        [ValidateNotNull()]
        [CloudNative.CloudEvents.CloudEvent]
        $CloudEvent,

        [Parameter(Mandatory = $true, ValueFromPipelineByPropertyName = $true)]
        [ValidateNotNullOrEmpty()]
        [object]
        $Data,

        # CloudEvent 'datacontenttype' attribute. Content type of the 'data' attribute value.
        # This attribute enables the data attribute to carry any type of content, whereby
        # format and encoding might differ from that of the chosen event format.
        [Parameter(ValueFromPipelineByPropertyName = $true)]
        [string]
        $DataContentType,

        [Parameter(ValueFromPipelineByPropertyName = $true)]
        [System.Uri]
        $DataSchema)

    BEGIN {
        $explicitData = $PSBoundParameters.ContainsKey('Data')
        $explicitDataContentType = $PSBoundParameters.ContainsKey('DataContentType')
        $explicitDataSchema = $PSBoundParameters.ContainsKey('DataSchema')
    }

    PROCESS {
        $schemaValue = $null

        if ($MyInvocation.ExpectingInput -and
            $_ -is [CloudNative.CloudEvents.CloudEvent] -and
            -not $explicitData) {
            throw 'The Data parameter must be specified when a CloudEvent is piped directly.'
        }

        $recordDataContentType = $null
        $recordDataSchema = $null
        if ($MyInvocation.ExpectingInput -and $_ -isnot [CloudNative.CloudEvents.CloudEvent]) {
            $recordDataContentType = $_.PSObject.Properties['DataContentType']
            $recordDataSchema = $_.PSObject.Properties['DataSchema']
        }

        $setDataContentType = $explicitDataContentType -or $null -ne $recordDataContentType
        $contentType = $null
        if ($setDataContentType) {
            # https://github.com/cloudevents/spec/blob/main/cloudevents/spec.md#datacontenttype
            $contentType = New-Object `
                -TypeName 'System.Net.Mime.ContentType' `
                -ArgumentList ($DataContentType)
        }

        $setDataSchema = $explicitDataSchema -or $null -ne $recordDataSchema
        if ($explicitDataSchema) {
            $schemaValue = $DataSchema
        }
        elseif ($null -ne $recordDataSchema) {
            $schemaValue = $recordDataSchema.Value
            if ($null -ne $schemaValue) {
                $schemaValue = [System.Uri]$schemaValue
            }
        }

        if ($setDataSchema -and $null -ne $schemaValue) {
            Assert-CloudEventDataSchema $schemaValue
        }
        elseif ($explicitDataSchema) {
            Assert-CloudEventDataSchema $schemaValue
        }

        $cloudEvent.Data = $Data
        if ($setDataContentType) {
            $cloudEvent.DataContentType = $contentType
        }
        if ($setDataSchema -and $null -ne $schemaValue) {
            $cloudEvent.DataSchema = $schemaValue
        }

        Write-Output $CloudEvent
    }

}

function Set-CloudEventJsonData {
    <#
   .SYNOPSIS
   This function sets JSON format data in a cloud event.

   .DESCRIPTION
   This function converts a PowerShell hashtable to JSON format data and sets it in a cloud event.

   .PARAMETER CloudEvent
   Specifies the cloud event object that receives the data.

   .PARAMETER Data
   Specifies the PowerShell hashtable object that is set as JSON on the cloud event 'data' attribute.
   The 'datacontenttype' attribute is set to 'application/json'

   .PARAMETER Depth
   The maximum depth of the input hashtable specified on the `Data` parameter that will be converted to JSON.
   This parameter is passed on the `-Depth` parameter of the `ConvertTo-Json` cmdlet.
   The default value is 3

   .PARAMETER DataSchema
   Specifies the absolute URI of the schema that the cloud event 'data' adheres to.
   If omitted, the existing 'dataschema' attribute is preserved.

   .INPUTS
   System.Management.Automation.PSObject with CloudEvent, Data, or DataSchema properties.

   .OUTPUTS
   CloudNative.CloudEvents.CloudEvent

   .EXAMPLE
   $cloudEvent = New-CloudEvent -Type 'com.example.object.deleted.v2' -Source 'mailto:cncf-wg-serverless@lists.cncf.io' -Id '6e8bc430-9c3a-11d9-9669-0800200c9a66' -Time (Get-Date)
   $cloudEvent | Set-CloudEventJsonData -Data @{ 'key1' = 'value1'; 'key2' = 'value2'; }

   Sets JSON data to the cloud event

   .EXAMPLE
   [pscustomobject]@{ CloudEvent = $cloudEvent; Data = @{ key = 'value' } } | Set-CloudEventJsonData

   Sets JSON data from pipeline properties.
#>

    [OutputType([CloudNative.CloudEvents.CloudEvent])]
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true, ValueFromPipeline = $true, ValueFromPipelineByPropertyName = $true)]
        [Alias('InputObject', 'Event')]
        [ValidateNotNull()]
        [CloudNative.CloudEvents.CloudEvent]
        $CloudEvent,

        [Parameter(Mandatory = $true, ValueFromPipelineByPropertyName = $true)]
        [ValidateNotNull()]
        [Hashtable]
        $Data,

        [int]
        $Depth = 3,

        [Parameter(ValueFromPipelineByPropertyName = $true)]
        [System.Uri]
        $DataSchema)

    BEGIN {
        $explicitData = $PSBoundParameters.ContainsKey('Data')
        $explicitDataSchema = $PSBoundParameters.ContainsKey('DataSchema')
    }

    PROCESS {
        $schemaValue = $null

        if ($MyInvocation.ExpectingInput -and
            $_ -is [CloudNative.CloudEvents.CloudEvent] -and
            -not $explicitData) {
            throw 'The Data parameter must be specified when a CloudEvent is piped directly.'
        }

        $recordDataSchema = $null
        if ($MyInvocation.ExpectingInput -and $_ -isnot [CloudNative.CloudEvents.CloudEvent]) {
            $recordDataSchema = $_.PSObject.Properties['DataSchema']
        }

        $setDataSchema = $explicitDataSchema -or $null -ne $recordDataSchema
        if ($explicitDataSchema) {
            $schemaValue = $DataSchema
        }
        elseif ($null -ne $recordDataSchema) {
            $schemaValue = $recordDataSchema.Value
            if ($null -ne $schemaValue) {
                $schemaValue = [System.Uri]$schemaValue
            }
        }

        if ($setDataSchema -and $null -ne $schemaValue) {
            Assert-CloudEventDataSchema $schemaValue
        }
        elseif ($explicitDataSchema) {
            Assert-CloudEventDataSchema $schemaValue
        }

        # DataContentType is set to 'application/json'
        # https://github.com/cloudevents/spec/blob/main/cloudevents/spec.md#datacontenttype
        $dataContentType = New-Object `
            -TypeName 'System.Net.Mime.ContentType' `
            -ArgumentList ([System.Net.Mime.MediaTypeNames+Application]::Json)

        $serializedData = ConvertTo-Json -InputObject $Data -Depth $Depth

        $cloudEvent.DataContentType = $dataContentType
        $cloudEvent.Data = $serializedData
        if ($setDataSchema -and $null -ne $schemaValue) {
            $cloudEvent.DataSchema = $schemaValue
        }

        Write-Output $CloudEvent
    }

}

function Set-CloudEventXmlData {
    <#
   .SYNOPSIS
   This function sets XML format data in a cloud event.

   .DESCRIPTION
   This function converts a PowerShell hashtable to XML format data and sets it in a cloud event.

   .PARAMETER CloudEvent
   Specifies the cloud event object that receives the data.

   .PARAMETER Data
   Specifies the PowerShell hashtable object that is set as XML on the cloud event 'data' attribute.
   The 'datacontenttype' attribute is set to 'application/xml'

   .PARAMETER AttributesKeysInElementAttributes
   Specifies how to format the XML. If specified and the input Data hashtable has pairs of 'Attributes', 'Value' keys
   creates XML element with attributes, otherwise each key is formatted as XML element.
   If true
   @{'root' = @{'Attributes' = @{'att1' = 'true'}; 'Value' = 'val-1'}} would be '<root att1="true">val-1</root>'
   Otherwise
   @{'root' = @{'Attributes' = @{'att1' = 'true'}; 'Value' = 'val-1'}} would be '<root><Attributes><att1>true</att1></Attributes><Value>val-1</Value></root>'

   .PARAMETER DataSchema
   Specifies the absolute URI of the schema that the cloud event 'data' adheres to.
   If omitted, the existing 'dataschema' attribute is preserved.

   .INPUTS
   System.Management.Automation.PSObject with CloudEvent, Data, or DataSchema properties.

   .OUTPUTS
   CloudNative.CloudEvents.CloudEvent

   .EXAMPLE
   $cloudEvent = New-CloudEvent -Type 'com.example.object.deleted.v2' -Source 'mailto:cncf-wg-serverless@lists.cncf.io' -Id '6e8bc430-9c3a-11d9-9669-0800200c9a66' -Time (Get-Date)
   $cloudEvent | Set-CloudEventXmlData -Data @{ 'key1' = 'value1'; 'key2' = 'value2'; } -AttributesKeysInElementAttributes $true

   Sets XML data in the cloud event

   .EXAMPLE
   [pscustomobject]@{ CloudEvent = $cloudEvent; Data = @{ root = 'value' } } |
       Set-CloudEventXmlData -AttributesKeysInElementAttributes $false

   Sets XML data from pipeline properties.
#>

    [OutputType([CloudNative.CloudEvents.CloudEvent])]
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true, ValueFromPipeline = $true, ValueFromPipelineByPropertyName = $true)]
        [Alias('InputObject', 'Event')]
        [ValidateNotNull()]
        [CloudNative.CloudEvents.CloudEvent]
        $CloudEvent,

        [Parameter(Mandatory = $true, ValueFromPipelineByPropertyName = $true)]
        [ValidateNotNull()]
        [Hashtable]
        $Data,

        [Parameter(Mandatory = $true)]
        [bool]
        $AttributesKeysInElementAttributes,

        [Parameter(ValueFromPipelineByPropertyName = $true)]
        [System.Uri]
        $DataSchema)

    BEGIN {
        $explicitData = $PSBoundParameters.ContainsKey('Data')
        $explicitDataSchema = $PSBoundParameters.ContainsKey('DataSchema')
    }

    PROCESS {
        $schemaValue = $null

        if ($MyInvocation.ExpectingInput -and
            $_ -is [CloudNative.CloudEvents.CloudEvent] -and
            -not $explicitData) {
            throw 'The Data parameter must be specified when a CloudEvent is piped directly.'
        }

        $recordDataSchema = $null
        if ($MyInvocation.ExpectingInput -and $_ -isnot [CloudNative.CloudEvents.CloudEvent]) {
            $recordDataSchema = $_.PSObject.Properties['DataSchema']
        }

        $setDataSchema = $explicitDataSchema -or $null -ne $recordDataSchema
        if ($explicitDataSchema) {
            $schemaValue = $DataSchema
        }
        elseif ($null -ne $recordDataSchema) {
            $schemaValue = $recordDataSchema.Value
            if ($null -ne $schemaValue) {
                $schemaValue = [System.Uri]$schemaValue
            }
        }

        if ($setDataSchema -and $null -ne $schemaValue) {
            Assert-CloudEventDataSchema $schemaValue
        }
        elseif ($explicitDataSchema) {
            Assert-CloudEventDataSchema $schemaValue
        }

        # DataContentType is set to 'application/xml'
        $dataContentType = New-Object `
            -TypeName 'System.Net.Mime.ContentType' `
            -ArgumentList ([System.Net.Mime.MediaTypeNames+Application]::Xml)

        $serializedData = ConvertTo-CEDataXml -InputObject $Data -AttributesKeysInElementAttributes $AttributesKeysInElementAttributes

        $cloudEvent.DataContentType = $dataContentType
        $cloudEvent.Data = $serializedData
        if ($setDataSchema -and $null -ne $schemaValue) {
            $cloudEvent.DataSchema = $schemaValue
        }

        Write-Output $CloudEvent
    }

}
#endregion Set Data Functions

#region Read Data Functions
function Read-CloudEventData {
    <#
   .SYNOPSIS
   This function gets the data from a cloud event.

   .DESCRIPTION
   This function gets the data as-is from a cloud event. It is equivalent to accessing the Data property of a CloudEvent object.

   .PARAMETER CloudEvent
   Specifies the cloud event object to get data from.

   .EXAMPLE
   $cloudEvent = ConvertFrom-HttpMessage -Headers $httpResponse.Headers -Body $httpResponse.Content
   $cloudEvent | Read-CloudEventData

   Reads data from a cloud event received on the http response

   .EXAMPLE
   [pscustomobject]@{ CloudEvent = $cloudEvent } | Read-CloudEventData

   Reads data from an object with a CloudEvent property.

   .INPUTS
   CloudNative.CloudEvents.CloudEvent or an object with a CloudEvent property.

   .OUTPUTS
   System.Object
#>

    [OutputType([object])]
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true, ValueFromPipeline = $true, ValueFromPipelineByPropertyName = $true)]
        [Alias('InputObject', 'Event')]
        [ValidateNotNull()]
        [CloudNative.CloudEvents.CloudEvent]
        $CloudEvent
    )

    PROCESS {
        Write-Output $CloudEvent.Data
    }

}

function Read-CloudEventJsonData {
    <#
   .SYNOPSIS
   This function gets JSON format data from a cloud event as a PowerShell hashtable.

   .DESCRIPTION
   This function gets the data from a cloud event and converts it to a PowerShell hashtable.
   If the cloud event datacontenttype is not 'application/json' nothing is returned.

   .PARAMETER CloudEvent
   Specifies the cloud event object to get data from.

   .PARAMETER Depth
   Specifies how many levels of contained objects are included in the JSON representation. The default value is 3.

   .EXAMPLE
   $cloudEvent = ConvertFrom-HttpMessage -Headers $httpResponse.Headers -Body $httpResponse.Content
   $hashtable = $cloudEvent | Read-CloudEventJsonData

   Reads JSON data as a hashtable from a cloud event received on the http response

   .EXAMPLE
   [pscustomobject]@{ CloudEvent = $cloudEvent } | Read-CloudEventJsonData

   Reads JSON data from an object with a CloudEvent property.

   .INPUTS
   CloudNative.CloudEvents.CloudEvent or an object with a CloudEvent property.

   .OUTPUTS
   System.Collections.Hashtable
#>


    <#
   .DESCRIPTION
   Returns PowerShell hashtable that represents the CloudEvent Json Data
   if the data content type is 'application/json', otherwise otherwise non-terminating error and no result
#>

    [OutputType([hashtable])]
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true, ValueFromPipeline = $true, ValueFromPipelineByPropertyName = $true)]
        [Alias('InputObject', 'Event')]
        [ValidateNotNull()]
        [CloudNative.CloudEvents.CloudEvent]
        $CloudEvent,

        [int]
        $Depth = 3
    )

    PROCESS {

        # DataContentType is expected to be 'application/json'
        # https://github.com/cloudevents/spec/blob/main/cloudevents/spec.md#datacontenttype
        $dataContentType = New-Object `
            -TypeName 'System.Net.Mime.ContentType' `
            -ArgumentList ([System.Net.Mime.MediaTypeNames+Application]::Json)

        if ($CloudEvent.DataContentType -eq $dataContentType -or `
            ($CloudEvent.DataContentType -eq $null -and # Datacontent Type is Optional, if it is not specified we assume it is JSON as per https://github.com/cloudevents/spec/blob/v1.0.1/spec.md#datacontenttype
                $cloudEvent.Data -is [Newtonsoft.Json.Linq.JObject])) {

            $data = $cloudEvent.Data

            if ($cloudEvent.Data -is [byte[]]) {
                $data = [System.Text.Encoding]::UTF8.GetString($data)
            }

            $result = $data.ToString() | ConvertFrom-Json -AsHashtable -Depth $Depth

            Write-Output $result
        }
        else {
            Write-Error "Cloud Event '$($cloudEvent.Id)' has no json data"
        }
    }

}

function Read-CloudEventXmlData {
    <#
   .SYNOPSIS
   This function gets XML format data from a cloud event as a PowerShell hashtable.

   .DESCRIPTION
   This function gets the data from a cloud event and converts it to a PowerShell hashtable.
   If the cloud event datacontenttype is not 'application/xml' nothing is returned.

   .PARAMETER CloudEvent
   Specifies the cloud event object to get data from.

   .PARAMETER ConvertMode
   Specifies the how to convert the xml data to a hashtable
      'SkipAttributes' - Skips attributes of the XML elements. XmlElement is represented as a
         Key-Value pair where key is the xml element name, and the value is the xml element inner text

         Example:
            "<key att='true'>value1</key>" is converted to
            @{'key' = 'value-1'}

      'AlwaysAttrValue' - Each element is represented as a hashtable with two keys
         'Attributes' - key-value pair of the XML element attributes if any, otherwise null
         'Value' - string value representing the XML element inner text

         Example:
            "<key1 att='true'>value1</key1><key2>value2</key2>" is converted to
            @{
               'key1' = @{
                  'Attributes' = @{
                     'att' = 'true'
                  }
                  'Value' = 'value1'
               }
               'key2' = @{
                  'Attributes' = $null
                  'Value' = 'value2'
               }

             }
      'AttrValueWhenAttributes' - Uses 'SkipAttributes' for xml elements without attributes and
         'AlwaysAttrValue' for xml elements with attributes
         Example:
            "<key1 att='true'>value1</key1><key2>value2</key2>" is converted to
            @{
               'key1' = @{
                  'Attributes' = @{
                     'att' = 'true'
                  }
                  'Value' = 'value1'
               }
               'key2' = 'value2'
             }

   .EXAMPLE
   $cloudEvent = ConvertFrom-HttpMessage -Headers $httpResponse.Headers -Body $httpResponse.Content
   $hashtable = $cloudEvent | Read-CloudEventXmlData -ConvertMode AttrValueWhenAttributes

   Reads XML data as a hashtable from a cloud event received on the http response

   .EXAMPLE
   [pscustomobject]@{ CloudEvent = $cloudEvent } | Read-CloudEventXmlData -ConvertMode SkipAttributes

   Reads XML data from an object with a CloudEvent property.

   .INPUTS
   CloudNative.CloudEvents.CloudEvent or an object with a CloudEvent property.

   .OUTPUTS
   System.Collections.Hashtable
#>


    <#
   .DESCRIPTION
   Returns PowerShell hashtable that represents the CloudEvent Xml Data
   if the data content type is 'application/xml', otherwise non-terminating error and no result
#>

    [OutputType([hashtable])]
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true, ValueFromPipeline = $true, ValueFromPipelineByPropertyName = $true)]
        [Alias('InputObject', 'Event')]
        [ValidateNotNull()]
        [CloudNative.CloudEvents.CloudEvent]
        $CloudEvent,

        [Parameter(Mandatory = $true)]
        [ValidateSet("SkipAttributes", "AlwaysAttrValue", "AttrValueWhenAttributes")]
        [string]
        $ConvertMode
    )

    PROCESS {

        # DataContentType is expected to be 'application/xml'
        $dataContentType = New-Object `
            -TypeName 'System.Net.Mime.ContentType' `
            -ArgumentList ([System.Net.Mime.MediaTypeNames+Application]::Xml)

        if ($CloudEvent.DataContentType -eq $dataContentType) {

            $data = $cloudEvent.Data

            if ($cloudEvent.Data -is [byte[]]) {
                $data = [System.Text.Encoding]::UTF8.GetString($data)
            }

            $result = $data.ToString() | ConvertFrom-CEDataXml -ConvertMode $ConvertMode

            Write-Output $result
        }
        else {
            Write-Error "Cloud Event '$($cloudEvent.Id)' has no xml data"
        }
    }

}
#endregion Read Data Functions

#region HTTP Protocol Binding Conversion Functions
# Header values are percent-encoded as described in
# https://github.com/cloudevents/spec/blob/main/cloudevents/bindings/http-protocol-binding.md#3132-http-header-values
function ConvertTo-CEHttpHeaderValue {
    param(
        [string]
        $Value
    )

    # Encode the UTF-8 bytes outside U+0021-U+007E along with '%' and '"'.
    # A space is only encoded when it is leading or trailing.
    $bytes = [System.Text.UTF8Encoding]::new($false, $true).GetBytes($Value)
    $first = 0
    $last = $bytes.Length
    while ($first -lt $last -and $bytes[$first] -eq 0x20) { $first++ }
    while ($last -gt $first -and $bytes[$last - 1] -eq 0x20) { $last-- }

    $result = [System.Text.StringBuilder]::new($bytes.Length)
    for ($i = 0; $i -lt $bytes.Length; $i++) {
        $byte = $bytes[$i]
        if (($byte -eq 0x20 -and $i -ge $first -and $i -lt $last) -or
            ($byte -gt 0x20 -and $byte -lt 0x7F -and $byte -ne 0x22 -and $byte -ne 0x25)) {
            [void]$result.Append([char]$byte)
        }
        else {
            [void]$result.Append('%').Append($byte.ToString('X2'))
        }
    }
    $result.ToString()
}

function ConvertFrom-CEHttpHeaderValue {
    param(
        [string]
        $Value,

        # Keep double quotes as they are, e.g. for JSON values
        [switch]
        $KeepQuotes
    )

    $Value = $Value.Trim(' ', "`t")
    if ($Value.IndexOfAny([char[]]'%"') -lt 0) {
        return $Value
    }

    # Remove the double quotes and resolve the backslash escapes inside them
    $unquoted = [System.Text.StringBuilder]::new($Value.Length)
    $inQuotes = $false
    for ($i = 0; $i -lt $Value.Length; $i++) {
        $char = $Value[$i]
        if ($char -eq '"' -and -not $KeepQuotes) {
            $inQuotes = -not $inQuotes
        }
        elseif ($char -eq '\' -and $inQuotes -and $i + 1 -lt $Value.Length) {
            $i++
            [void]$unquoted.Append($Value[$i])
        }
        else {
            [void]$unquoted.Append($char)
        }
    }

    # Decode %XX once. A '%' that isn't followed by two hex digits is kept.
    $utf8 = [System.Text.UTF8Encoding]::new($false, $true)
    $bytes = $utf8.GetBytes($unquoted.ToString())
    $decoded = [System.IO.MemoryStream]::new($bytes.Length)
    for ($i = 0; $i -lt $bytes.Length; $i++) {
        if ($bytes[$i] -eq 0x25 -and $i + 2 -lt $bytes.Length) {
            $hex = [System.Text.Encoding]::ASCII.GetString($bytes, $i + 1, 2)
            if ($hex -match '^[0-9A-Fa-f]{2}$') {
                $decoded.WriteByte([Convert]::ToByte($hex, 16))
                $i += 2
                continue
            }
        }
        $decoded.WriteByte($bytes[$i])
    }

    try {
        $utf8.GetString($decoded.ToArray())
    }
    catch {
        throw "HTTP header value '$Value' is not valid UTF-8 after percent-decoding"
    }
}

function ConvertTo-HttpMessage {
    <#
   .SYNOPSIS
   This function converts a cloud event object to a Http Message.

   .DESCRIPTION
   This function converts a cloud event object to a PSObject with Headers and Body properties.
   The Headers property is a hashtable suitable for the Headers parameter of Invoke-WebRequest.
   The Body property is byte[] suitable for the Body parameter of Invoke-WebRequest.

   .PARAMETER CloudEvent
   Specifies the cloud event object to convert.

   .PARAMETER ContentMode
   Specifies the cloud event content mode. Structured and Binary content modes are supported.

   .EXAMPLE
   $cloudEvent = New-CloudEvent -Type 'com.example.object.deleted.v2' -Source 'mailto:cncf-wg-serverless@lists.cncf.io' -Id '6e8bc430-9c3a-11d9-9669-0800200c9a66' -Time (Get-Date)
   $cloudEvent | Set-CloudEventJsonData -Data @{ 'key1' = 'value1'; 'key2' = 'value2'; }

   $cloudEvent | ConvertTo-HttpMessage -ContentMode Binary

   Converts a cloud event object to Headers and Body formatted in Binary content mode.

   .EXAMPLE
   $cloudEvent = New-CloudEvent -Type 'com.example.object.deleted.v2' -Source 'mailto:cncf-wg-serverless@lists.cncf.io' -Id '6e8bc430-9c3a-11d9-9669-0800200c9a66' -Time (Get-Date)
   $cloudEvent | Set-CloudEventJsonData -Data @{ 'key1' = 'value1'; 'key2' = 'value2'; }

   $cloudEvent | ConvertTo-HttpMessage -ContentMode Structured

   Converts a cloud event object to Headers and Body formatted in Structured content mode.

   .EXAMPLE
   $httpMessage = New-CloudEvent -Type 'com.example.object.deleted.v2' -Source 'mailto:cncf-wg-serverless@lists.cncf.io' -Id '6e8bc430-9c3a-11d9-9669-0800200c9a66' -Time (Get-Date) | `
                  Set-CloudEventJsonData -Data @{ 'key1' = 'value1'; 'key2' = 'value2'; } | `
                  ConvertTo-HttpMessage -ContentMode Structured

   Invoke-WebRequest -Uri 'http://localhost:52673/' -Headers $httpMessage.Headers -Body $httpMessage.Body

   Sends a cloud event http requests to a server

   .INPUTS
   CloudNative.CloudEvents.CloudEvent

   .OUTPUTS
   System.Management.Automation.PSCustomObject with Headers and Body properties.
#>

    [OutputType([PSCustomObject])]
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true, ValueFromPipeline = $true)]
        [Alias('InputObject', 'Event')]
        [ValidateNotNull()]
        [CloudNative.CloudEvents.CloudEvent]
        $CloudEvent,

        [Parameter(Mandatory = $true)]
        [CloudNative.CloudEvents.ContentMode]
        $ContentMode)

    PROCESS {
        # Output Object
        $result = New-Object -TypeName PSCustomObject
        $result.PSTypeNames.Insert(0, 'CloudEvents.HttpMessage')

        $cloudEventFormatter = New-Object 'CloudNative.CloudEvents.JsonEventFormatter'

        $HttpHeaderPrefix = "ce-";
        $SpecVersionHttpHeader1 = $HttpHeaderPrefix + "cloudEventsVersion";
        $SpecVersionHttpHeader2 = $HttpHeaderPrefix + "specversion";

        $headers = @{}

        # Build HTTP headers
        foreach ($attribute in $cloudEvent.GetAttributes()) {
            if (-not $attribute.Key.Equals([CloudNative.CloudEvents.CloudEventAttributes]::DataAttributeName($cloudEvent.SpecVersion)) -and `
                    -not $attribute.Key.Equals([CloudNative.CloudEvents.CloudEventAttributes]::DataContentTypeAttributeName($cloudEvent.SpecVersion))) {
                if ($attribute.Value -is [string]) {
                    $headerValue = $attribute.Value.ToString()
                }
                elseif ($attribute.Value -is [DateTime]) {
                    $headerValue = $attribute.Value.ToUniversalTime().ToString('yyyy-MM-ddTHH:mm:ss.fffZ')
                }
                elseif ($attribute.Value -is [Uri] -or $attribute.Value -is [int]) {
                    $headerValue = $attribute.Value.ToString()
                }
                else {
                    $headerValue = [System.Text.Encoding]::UTF8.GetString($cloudEventFormatter.EncodeAttribute($cloudEvent.SpecVersion, $attribute.Key,
                            $attribute.Value,
                            $cloudEvent.Extensions.Values))
                }
                $headers.Add(($HttpHeaderPrefix + $attribute.Key), (ConvertTo-CEHttpHeaderValue $headerValue))
            }
        }

        # Add Headers property to the output object
        $result | Add-Member -MemberType NoteProperty -Name 'Headers' -Value $headers

        # Process Structured Mode
        # Structured Mode supports non-batching JSON format only
        # https://github.com/cloudevents/spec/blob/v1.0.1/http-protocol-binding.md#14-event-formats
        if ($ContentMode -eq [CloudNative.CloudEvents.ContentMode]::Structured) {
            # Format Body as byte[]
            $contentType = $null

            # CloudEventFormatter is instance of 'CloudNative.CloudEvents.JsonEventFormatter' from the
            # .NET CloudEvents SDK for the purpose of fomatting structured mode
            $buffer = $cloudEventFormatter.EncodeStructuredEvent($cloudEvent, [ref] $contentType)
            $result | Add-Member -MemberType NoteProperty -Name 'Body' -Value $buffer
            $result.Headers.Add('Content-Type', $contentType.ToString())
        }

        # Process Binary Mode
        if ($ContentMode -eq [CloudNative.CloudEvents.ContentMode]::Binary) {
            $bodyData = $null

            if ($cloudEvent.DataContentType -ne $null) {
                $result.Headers.Add('Content-Type', $cloudEvent.DataContentType.ToString())
            }

            if ($cloudEvent.Data -is [byte[]]) {
                $bodyData = $cloudEvent.Data
            }
            elseif ($cloudEvent.Data -is [string]) {
                $bodyData = [System.Text.Encoding]::UTF8.GetBytes($cloudEvent.Data.ToString())
            }
            elseif ($cloudEvent.Data -is [IO.Stream]) {
                $buffer = New-Object 'byte[]' -ArgumentList 1024

                $ms = New-Object 'IO.MemoryStream'

                try {
                    $read = 0
                    while (($read = $cloudEvent.Data.Read($buffer, 0, 1024)) -gt 0) {
                        $ms.Write($buffer, 0, $read);
                    }
                    $bodyData = $ms.ToArray()
                }
                finally {
                    $ms.Dispose()
                }

            }
            else {
                $bodyData = $cloudEventFormatter.EncodeAttribute($cloudEvent.SpecVersion,
                    [CloudNative.CloudEvents.CloudEventAttributes]::DataAttributeName($cloudEvent.SpecVersion),
                    $cloudEvent.Data, $cloudEvent.Extensions.Values)
            }

            # Add Body property to the output object
            $result | Add-Member -MemberType NoteProperty -Name 'Body' -Value $bodyData
        }

        Write-Output $result
    }
}

function ConvertFrom-HttpMessage {
    <#
   .SYNOPSIS
   This function converts a Http Message to a cloud event object

   .DESCRIPTION
   This function converts a Http Message (Headers and Body) to a cloud event object.
   Results of Invoke-WebRequest that contain a cloud event can be piped to this function;
   its 'Headers' and 'Content' properties bind to the 'Headers' and 'Body' parameters.

   .PARAMETER Headers
   Specifies the HTTP headers as an IDictionary.

   .PARAMETER Body
   Specifies the Http body as string or byte[].

   .INPUTS
   System.Management.Automation.PSObject with Headers and Body or Content properties.

   .OUTPUTS
   CloudNative.CloudEvents.CloudEvent

   .EXAMPLE
   $httpResponse = Invoke-WebRequest -Uri 'http://localhost:52673/' -Headers $httpMessage.Headers -Body $httpMessage.Body
   $cloudEvent = ConvertFrom-HttpMessage -Headers $httpResponse.Headers -Body $httpResponse.Content

   Converts a http response to a cloud event object

   .EXAMPLE
   $httpResponse | ConvertFrom-HttpMessage

   Converts a CloudEvents HTTP response received by Invoke-WebRequest.
#>

    [OutputType([CloudNative.CloudEvents.CloudEvent])]
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true, ValueFromPipelineByPropertyName = $true)]
        [ValidateNotNull()]
        [System.Collections.IDictionary]
        $Headers,

        [Parameter(ValueFromPipelineByPropertyName = $true)]
        [Alias('Content')]
        [object]
        $Body)

    PROCESS {
        $normalizedHeaders = [System.Collections.Generic.Dictionary[string, object]]::new(
            [System.StringComparer]::OrdinalIgnoreCase)
        foreach ($header in $Headers.GetEnumerator()) {
            $normalizedHeaders[[string]$header.Key] = $header.Value
        }
        $Headers = $normalizedHeaders

        $HttpHeaderPrefix = "ce-";
        $SpecVersionHttpHeader = $HttpHeaderPrefix + "specversion";

        $result = $null

        # Always Convert Body to byte[]
        # Conversion works with byte[] while
        # body can be string in HTTP responses
        # for text content type
        if ($Body -is [string]) {
            $Body = [System.Text.Encoding]::UTF8.GetBytes($Body)
        }

        $ContentType = $Headers['Content-Type']
        if ($ContentType -is [array]) {
            # Get the first content-type value
            $ContentType = $ContentType[0]
        }

        # Content-Type is optional in binary mode, e.g. for an event without data
        # https://github.com/cloudevents/spec/blob/main/cloudevents/bindings/http-protocol-binding.md#311-http-content-type
        if ($null -ne $ContentType -and
            $ContentType.StartsWith([CloudNative.CloudEvents.CloudEvent]::MediaType,
                [StringComparison]::InvariantCultureIgnoreCase)) {

            # Handle Structured Mode
            $ctParts = $ContentType.Split(';')
            if ($ctParts[0].Trim().StartsWith(([CloudNative.CloudEvents.CloudEvent]::MediaType) + ([CloudNative.CloudEvents.JsonEventFormatter]::MediaTypeSuffix),
                    [StringComparison]::InvariantCultureIgnoreCase)) {

                # Structured Mode supports non-batching JSON format only
                # https://github.com/cloudevents/spec/blob/v1.0.1/http-protocol-binding.md#14-event-formats

                # .NET SDK 'CloudNative.CloudEvents.JsonEventFormatter' type is used
                # to decode the Structured Mode CloudEvents

                $json = [System.Text.Encoding]::UTF8.GetString($Body)
                $jObject = [Newtonsoft.Json.Linq.JObject]::Parse($json)
                $formatter = New-Object 'CloudNative.CloudEvents.JsonEventFormatter'
                $result = $formatter.DecodeJObject($jObject, $null)

                $result.Data = $result.Data
            }
            else {
                # Throw error for unsupported encoding
                throw "Unsupported CloudEvents encoding"
            }
        }
        else {
            # Handle  Binary Mode
            $version = $null
            $specVersion = $Headers[$SpecVersionHttpHeader] | Select-Object -First 1
            if ($null -ne $specVersion) {
                try {
                    $specVersion = ConvertFrom-CEHttpHeaderValue $specVersion
                }
                catch {
                    # Not valid UTF-8 after percent-decoding, so not a supported spec version
                    $specVersion = $null
                }
            }

            if ($null -ne $specVersion -and $specVersion.StartsWith('1.0')) {
                # We do support the 1.0 cloud event version
                $version = [CloudNative.CloudEvents.CloudEventsSpecVersion]::V1_0
            }

            if ($null -ne $version) {
                # SpecVersion is REQUIRED attribute, it it is not specified this is not a CloudEvent
                # https://github.com/cloudevents/spec/blob/v1.0.1/spec.md#specversion
                $cloudEvent = New-Object `
                -TypeName 'CloudNative.CloudEvents.CloudEvent' `
                -ArgumentList @($version, $null);

                $attributes = $cloudEvent.GetAttributes();

                # Get attributes from HTTP Headers
                foreach ($httpHeader in $Headers.GetEnumerator()) {
                    if ($httpHeader.Key.Equals($SpecVersionHttpHeader, [StringComparison]::InvariantCultureIgnoreCase)) {
                        continue
                    }

                    if ($httpHeader.Key.StartsWith($HttpHeaderPrefix, [StringComparison]::InvariantCultureIgnoreCase)) {
                        $headerValue = $httpHeader.Value
                        if ($headerValue -is [array]) {
                            # Get the first object
                            $headerValue = $headerValue[0]
                        }
                        if ($null -eq $headerValue) {
                            continue
                        }
                        $name = $httpHeader.Key.Substring(3);

                        # Abolished structures in headers in 1.0
                        # Only a JSON array is decoded. A value that isn't valid JSON, e.g. '[draft]', stays a string.
                        $decoded = $false
                        if ($headerValue.StartsWith("[") -and $headerValue.EndsWith("]")) {
                            $jsonFormatter = New-Object 'CloudNative.CloudEvents.JsonEventFormatter'

                            try {
                                $attributes[$name] = $jsonFormatter.DecodeAttribute($version, $name,
                                    [System.Text.Encoding]::UTF8.GetBytes((ConvertFrom-CEHttpHeaderValue $headerValue -KeepQuotes)), $null);
                                $decoded = $true
                            }
                            catch {
                                Write-Verbose "Header '$($httpHeader.Key)' is not a JSON array, keeping it as a string"
                            }
                        }

                        if (-not $decoded) {
                            $attributes[$name] = ConvertFrom-CEHttpHeaderValue $headerValue
                        }
                    }
                }

                # Verify parsed attributes from HTTP Headers
                if ($null -ne $attributes['datacontenttype']) {
                    # ce-datatype is prohibitted by the protocol -> throw error
                    # https://github.com/cloudevents/spec/blob/v1.0.1/http-protocol-binding.md#311-http-content-type
                    throw "'ce-datacontenttype' HTTP header is prohibited for Binary ContentMode CloudEvent"
                }

                if ($ContentType -is [string]) {
                    $cloudEvent.DataContentType = New-Object 'System.Net.Mime.ContentType' -ArgumentList @($ContentType)
                }

                # Id, Type, and Source are reuiqred to be non-empty strings otherwise consider this is not a CloudEvent
                # https://github.com/cloudevents/spec/blob/v1.0.1/spec.md#required-attributes
                if ( -not [string]::IsNullOrEmpty($cloudEvent.Id) -and `
                     -not [string]::IsNullOrEmpty($cloudEvent.Source) -and `
                     -not [string]::IsNullOrEmpty($cloudEvent.Type)) {
                    # Get Data from HTTP Body
                    $cloudEvent.Data = $Body

                    $result = $cloudEvent
                }
            }
        }

        Write-Output $result
    }
}
#endregion HTTP Protocol Binding Conversion Functions